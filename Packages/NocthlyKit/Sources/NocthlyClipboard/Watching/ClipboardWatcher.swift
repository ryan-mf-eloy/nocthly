import Foundation
import NocthlyCore

/// The history of what is copied. macOS tells nobody when that happens, so while the history is on this looks at a number
/// that grows with each copy: often while somebody uses the Mac, seldom when nobody does, and never when nobody can.
///
/// Create it with the other services, call `start()` once and `stop()` when the app quits.
@MainActor
public final class ClipboardWatcher: ClipboardService {
    enum Pace {
        static let normal: TimeInterval = 0.6
        static let idle: TimeInterval = 3
        static let idleAfter: TimeInterval = 60
        /// Between seeing that something was copied and reading it. An app writes in steps, and what says "this is a
        /// secret" can be the last one.
        static let settling: TimeInterval = 0.1
        /// How long a password manager waits before it empties the clipboard, with some room.
        static let clearing: TimeInterval = 90
        /// The same for a browser: what is copied in a private window lasts 5 minutes in Chrome and 8 in Safari.
        static let clearingOfBrowser: TimeInterval = 600
        /// For an app that copies as it goes away.
        static let leaving: TimeInterval = 1
        static let day: TimeInterval = 86_400
    }

    /// The most that is kept, without the pinned ones.
    static let limit = 1_000
    /// Copies between two cleanings, so that a busy day does not go far beyond the limit.
    static let copiesPerPruning = 50

    private let clips: any ClipsRepository
    private let store: SettingsStore
    private let pasteboard: any Pasteboard
    private let world: any ClipboardWorld
    private let time: WatchTime
    private let app: Clip.Source?
    private let compress: @Sendable (Data) -> Data?

    private var settings = AppSettings.Clipboard()
    private var isRunning = false
    /// On and not paused. A pause is over when this says so, and not a moment before by the clock: what was copied until
    /// then stays out.
    private var isOn = false
    private var tasks: [Task<Void, Never>] = []
    private var loop: Task<Void, Never>?
    private var pauseEnd: Task<Void, Never>?

    private let current = MutexBox(ClipboardStatus())
    private let broadcaster = ChangeBroadcaster<ClipboardStatus>()

    /// The change count of what was already dealt with.
    private var seen = 0
    /// One that had nothing on it a moment ago. The app may still be about to write.
    private var emptySeen: Int?
    private(set) var isBusy = false
    private var absences: Set<WorldEvent.Absence> = []
    /// What macOS said about reading when it did not let it happen.
    private var refusedAccess: PasteboardAccess?

    private var front: Clip.Source?
    private var recent: [(app: Clip.Source, left: Date)] = []
    private var lastLook = Date.distantPast

    /// The last thing kept, while it is the newest and the app that copied it may still empty the clipboard.
    private var newest: (id: UUID, until: Date)?
    private var lastPruning = Date.distantPast
    private var copiesSincePruning = 0

    /// - Parameters:
    ///   - app: this app, for what it copies itself and says so.
    ///   - compress: writes a TIFF as a PNG.
    init(
        clips: any ClipsRepository, settings: SettingsStore, pasteboard: any Pasteboard, world: any ClipboardWorld, time: WatchTime = .system,
        app: Clip.Source? = nil, compress: @escaping @Sendable (Data) -> Data? = { _ in nil }
    ) {
        self.clips = clips
        store = settings
        self.pasteboard = pasteboard
        self.world = world
        self.time = time
        self.app = app
        self.compress = compress
    }

    public nonisolated func alwaysLeavesOut(_ bundleID: String) -> Bool { PasswordApps.name(of: bundleID) != nil }

    // MARK: Life cycle

    /// Follows the settings from now on.
    public func start() {
        guard !isRunning else { return }
        let updates = store.updates(), events = world.events()
        front = world.frontApp
        follow(store.settings.clipboard)
        isRunning = true
        waitForTheEndOfThePause()
        reschedule()
        tasks = [
            Task { [weak self] in for await settings in updates { self?.follow(settings.clipboard) } },
            Task { [weak self] in for await event in events { await self?.notice(event) } },
            // Also when it is off: what was kept before still gets old.
            Task { [weak self] in await self?.prune() },
        ]
    }

    public func stop() {
        isRunning = false
        for task in tasks + [loop, pauseEnd].compactMap({ $0 }) { task.cancel() }
        tasks = []
        loop = nil
        pauseEnd = nil
    }

    private func follow(_ settings: AppSettings.Clipboard) {
        let old = self.settings
        guard settings != old else { return }
        self.settings = settings
        let isSwitchedOn = settings.isEnabled && !old.isEnabled && isRunning
        if isSwitchedOn {
            refusedAccess = nil
            // Whoever switches it on wants it on.
            if settings.pausedUntil != nil {
                self.settings.pausedUntil = nil
                store.settings.clipboard.pausedUntil = nil
            }
        }
        let wasOn = isOn
        isOn = self.settings.isEnabled && !(self.settings.pausedUntil.map { $0 > time.now() } ?? false)
        if isOn, !wasOn { begin(asking: isSwitchedOn) }
        if settings.keepsDays != old.keepsDays, isRunning { Task { await prune() } }
        waitForTheEndOfThePause()
        reschedule()
        publish()
    }

    /// What is on the clipboard now was there before the person asked for this, so it stays out.
    private func begin(asking: Bool) {
        if newest != nil, pasteboard.changeCount != seen {
            // A password copied right before a pause, and gone during it.
            if pasteboard.types.isEmpty { Task { [id = newest?.id] in await takeOut(id) } }
            newest = nil
        }
        seen = pasteboard.changeCount
        emptySeen = nil
        lastLook = time.now()
        recent = []
        switch pasteboard.access {
        case .denied: refusedAccess = .denied
        case .asks: refusedAccess = .asks
        case .undecided: if asking { ask() }
        case .allowed: break
        }
    }

    /// macOS may ask the person if this app can read what others copy. That has to come right after they switched it on,
    /// and not out of nowhere with the next copy. What is read is dropped.
    ///
    /// The question is also what puts the app in the System Settings. A yes is only for that once: until the person allows it
    /// there for good, macOS would ask again with every copy.
    private func ask() {
        let rules = ClipGuard(settings), types = pasteboard.types
        let around = ClipGuard.Circumstances(apps: suspects(at: time.now()), isSecureInputOn: world.isSecureInputOn)
        guard rules.mark(in: types) == nil, rules.refusal(in: around, at: time.now()) == nil, !types.contains(PasteType.remote) else { return }
        for item in pasteboard.items {
            guard let type = item.types.first(where: { [PasteType.text, PasteType.file, PasteType.url].contains($0) }) else { continue }
            let isUnread = item.data(for: type) == nil
            if isUnread || pasteboard.access == .asks { refusedAccess = pasteboard.access }
            return
        }
    }

    // MARK: The person

    public nonisolated func status() -> AsyncStream<ClipboardStatus> { broadcaster.stream(startingWith: current.withLock { $0 }) }

    /// Until `date`, or until the person says so.
    public nonisolated func pause(until date: Date?) { Task { @MainActor in setPause(until: date ?? .distantFuture) } }
    public nonisolated func resume() { Task { @MainActor in setPause(until: nil) } }
    public func openSettings() { world.openPrivacySettings() }

    private func setPause(until date: Date?) {
        store.settings.clipboard.pausedUntil = date
        follow(store.settings.clipboard)
        // The person wants another try, and macOS may have forgotten that they said no.
        guard date == nil, isOn, refusedAccess != nil else { return }
        refusedAccess = nil
        begin(asking: true)
        reschedule()
        publish()
    }

    public func copy(_ id: UUID, asPlainText: Bool) async throws {
        guard var clip = try await clips.clip(id: id), let payload = try await clips.payload(of: id) else { throw ClipboardError.gone }
        guard pasteboard.write(asPlainText ? Self.plain(clip, payload) : payload, mark: PasteType.fromHistory) else { throw ClipboardError.refused }
        seen = pasteboard.changeCount
        emptySeen = nil
        newest = nil
        clip.copiedAt = time.now()
        // It is on the clipboard already, so not going up in the list is no reason to say that it failed.
        _ = try? await clips.save(clip, payload: payload)
    }

    /// The whole text when there is one, since what is shown can be shorter.
    private static func plain(_ clip: Clip, _ payload: ClipPayload) -> ClipPayload {
        guard clip.kind != .image else { return payload }
        let written = clip.kind == .text ? payload.items.compactMap { $0.representations.first { $0.type == PasteType.text }?.data } : []
        let text = written.isEmpty ? Data(clip.text.utf8) : Data(written.joined(separator: Data("\n".utf8)))
        return ClipPayload(items: [.init(representations: [.init(type: PasteType.text, data: text)])])
    }

    // MARK: When to look

    /// Nobody is asked again with every copy, neither who said no nor who said yes.
    private var isStuck: Bool { refusedAccess == .denied || refusedAccess == .asks }

    /// How long between two looks, or `nil` when nobody looks.
    var pace: TimeInterval? {
        guard isRunning, isOn, absences.isEmpty else { return nil }
        // Only the System Settings can change it, and macOS does not say when they do.
        if isStuck { return front?.bundleID == Self.systemSettings ? 1 : nil }
        return world.idleTime >= Pace.idleAfter ? Pace.idle : Pace.normal
    }

    private static let systemSettings = "com.apple.systempreferences"

    private func reschedule() {
        guard pace != nil else {
            // One that is in the middle of something ends by itself when it is done.
            if !isBusy {
                loop?.cancel()
                loop = nil
            }
            return
        }
        guard loop == nil else { return }
        loop = Task { [weak self, time] in
            while let pace = self?.pace {
                do { try await time.sleep(pace, pace / 3) } catch { return }
                await self?.look()
            }
            self?.loop = nil
        }
    }

    private func waitForTheEndOfThePause() {
        pauseEnd?.cancel()
        pauseEnd = nil
        guard isRunning, settings.isEnabled, !isOn, let end = settings.pausedUntil, end != .distantFuture else { return }
        pauseEnd = Task { [weak self, time] in
            do { try await time.sleep(end.timeIntervalSince(time.now()), 1) } catch { return }
            self?.setPause(until: nil)
        }
    }

    private func publish() {
        let state: ClipboardStatus.State = if !settings.isEnabled {
            .off
        } else if !isOn {
            .paused(until: settings.pausedUntil == .distantFuture ? nil : settings.pausedUntil)
        } else if refusedAccess != nil {
            .blocked
        } else {
            .watching
        }
        report { $0.state = state }
    }

    private func report(_ change: (inout ClipboardStatus) -> Void) {
        var status = current.withLock { $0 }
        change(&status)
        guard status != current.withLock({ $0 }) else { return }
        let new = status
        current.withLock { $0 = new }
        broadcaster.send(new)
    }

    private func refuse(_ refusal: ClipRefusal) { report { $0.refusal = refusal } }

    // MARK: The world

    private func notice(_ event: WorldEvent) async {
        switch event {
        case .activated(let app):
            // Whatever changed until now is of the app that was there.
            await look()
            changeFront(to: app)
            if app?.bundleID.lowercased() == "com.apple.loginwindow" {
                absences.insert(.locked)
            } else {
                // Somebody is using an app, whatever was not told.
                absences = []
            }
            if isStuck { checkAccess() }
        case .away(let absence): absences.insert(absence)
        case .back(let absence):
            absences.remove(absence)
            await look()
        }
        reschedule()
    }

    private func changeFront(to app: Clip.Source?) {
        guard app != front else { return }
        if let front { recent.append((front, time.now())) }
        front = app
    }

    /// Any of them may have made the last copy.
    private func suspects(at now: Date) -> [Clip.Source] {
        recent.removeAll { $0.left < lastLook - Pace.leaving }
        return [front].compactMap { $0 } + recent.map(\.app)
    }

    private func checkAccess() {
        let access = pasteboard.access
        guard let refused = refusedAccess, access != refused, access != .denied else { return }
        refusedAccess = nil
        begin(asking: false)
        publish()
    }

    // MARK: Looking

    private func look() async {
        guard pace != nil, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        if isStuck { return checkAccess() }
        let now = time.now(), apps = suspects(at: now), source = front
        lastLook = now
        if pasteboard.changeCount != seen {
            await take(from: source, apps: apps)
        } else if let newest, now > newest.until {
            self.newest = nil
            // What a browser lets expire may be gone without a change being counted.
            if pasteboard.types.isEmpty { await takeOut(newest.id) }
        }
        // The one that did not tell yet that it came to the front.
        changeFront(to: world.frontApp)
        if copiesSincePruning >= Self.copiesPerPruning || time.now().timeIntervalSince(lastPruning) >= Pace.day { await prune() }
    }

    private func take(from source: Clip.Source?, apps: [Clip.Source]) async {
        var isSecure = world.isSecureInputOn
        guard (try? await time.sleep(Pace.settling, 0)) != nil else { return }
        isSecure = isSecure || world.isSecureInputOn
        let count = pasteboard.changeCount, types = pasteboard.types
        guard count != seen else { return }

        if types.isEmpty {
            // Seen twice, or it is an app that is still writing.
            guard emptySeen == count else { emptySeen = count; return }
            seen = count
            defer { newest = nil }
            return await takeOut(newest?.id)
        }
        func leave(_ refusal: ClipRefusal? = nil) {
            seen = count
            newest = nil
            if let refusal { refuse(refusal) }
        }

        // What comes out of the history is already there. What comes from the phone would be fetched over the air, and a
        // password copied there says nothing of itself.
        guard !types.contains(PasteType.fromHistory), !types.contains(PasteType.remote) else { return leave() }
        let now = time.now(), rules = ClipGuard(settings)
        if let mark = rules.mark(in: types) { return leave(mark == .secret ? ClipRefusal(reason: .concealed, date: now) : nil) }
        var around = ClipGuard.Circumstances(apps: apps, isSecureInputOn: isSecure)
        if let refusal = rules.refusal(in: around, at: now) { return leave(refusal) }
        let access = pasteboard.access
        if access == .denied || access == .asks { return block(access) }

        let items = pasteboard.items
        // Before asking anything of each of them.
        guard items.count <= ClipReader.Limit.items else { return leave(ClipRefusal(reason: .tooLarge, date: now)) }
        around.declaredSource = Self.note(PasteType.source, in: items)
        around.page = Self.note(PasteType.page, in: items)
        if let refusal = rules.refusal(in: around, at: now) { return leave(refusal) }
        guard ClipReader.canKeep(items.isEmpty ? types : items.flatMap(\.types)) else { return leave() }
        guard let copy = ClipReader.read(pasteboard) else { return leave(ClipRefusal(reason: .tooLarge, date: now)) }
        // Something else came meanwhile, and what was read may be half of each.
        guard pasteboard.changeCount == count else { return }
        if copy.isEmpty { return access == .allowed ? leave() : block(access) }
        // This reading can have been the first one, with the question.
        let refused = pasteboard.access == .asks ? PasteboardAccess.asks : nil
        if refusedAccess != refused {
            refusedAccess = refused
            publish()
        }
        let previous = newest?.id
        leave()
        if copy.isEmptyText { return await takeOut(previous) }

        let isOurs = app != nil && around.declaredSource?.lowercased() == app?.bundleID.lowercased()
        switch await Self.examine(copy, rules, source: isOurs ? app : source, at: now, compress) {
        case .nothing: break
        case .refused(let reason): refuse(ClipRefusal(reason: reason, date: now))
        case .kept(let result):
            // Switched off, or paused, while it was being looked at.
            guard isOn else { return }
            guard let saved = try? await clips.save(result.clip, payload: result.payload) else {
                if isOn { refuse(ClipRefusal(reason: .notWritten, date: now)) }
                return
            }
            copiesSincePruning += 1
            let isBrowser = source.map { ClipGuard.isBrowser($0.bundleID) } ?? false
            if seen == count { newest = (saved.id, now + (isBrowser ? Pace.clearingOfBrowser : Pace.clearing)) }
        }
    }

    /// The little an app writes about its copy.
    private static func note(_ type: String, in items: [any PasteboardItem]) -> String? {
        for item in items where item.types.contains(type) {
            if let data = item.data(for: type) { return ClipReader.string(data) }
        }
        return nil
    }

    private enum Verdict: Sendable {
        case kept(ClipReader.Result)
        case refused(ClipRefusal.Reason)
        case nothing
    }

    /// Everything slow, away from the main thread.
    @concurrent private nonisolated static func examine(
        _ copy: RawCopy, _ rules: ClipGuard, source: Clip.Source?, at date: Date, _ compress: @Sendable (Data) -> Data?
    ) async -> Verdict {
        switch ClipReader.clip(from: copy, source: source, at: date, compress: compress) {
        case .nothing: .nothing
        case .tooLarge: .refused(.tooLarge)
        case .kept(let result): rules.refusal(of: result.words).map(Verdict.refused) ?? .kept(result)
        }
    }

    private func block(_ access: PasteboardAccess) {
        seen = pasteboard.changeCount
        newest = nil
        // It can have changed with the answer of the person.
        refusedAccess = pasteboard.access == .allowed ? access : pasteboard.access
        publish()
    }

    /// Password managers empty the clipboard a while after they copy, and hardly anybody else does.
    private func takeOut(_ id: UUID?) async {
        guard let id, let clip = try? await clips.clip(id: id), !clip.isPinned, (try? await clips.delete(id: id)) != nil else { return }
        refuse(ClipRefusal(reason: .cleared, date: time.now()))
    }

    private func prune() async {
        let now = time.now()
        lastPruning = now
        copiesSincePruning = 0
        let days = store.settings.clipboard.keepsDays
        try? await clips.prune(copiedBefore: days > 0 ? now.addingTimeInterval(-Double(days) * Pace.day) : nil, keeping: Self.limit)
    }
}

public enum ClipboardError: LocalizedError, Hashable, Sendable {
    /// It was forgotten or deleted meanwhile.
    case gone
    /// macOS did not take it.
    case refused

    public var errorDescription: String? {
        switch self {
        case .gone: L("Este item não está mais no histórico.", "This item is no longer in the history.")
        case .refused: L("O macOS não aceitou a cópia. Tente de novo.", "macOS did not take the copy. Try again.")
        }
    }
}
