import Foundation
import NocthlyCore
@testable import NocthlyClipboard

extension Clip.Source {
    static let mail = Self(bundleID: "com.apple.mail", name: "Mail")
    static let safari = Self(bundleID: "com.apple.Safari", name: "Safari")
    static let notes = Self(bundleID: "com.apple.Notes", name: "Notes")
    static let onePassword = Self(bundleID: "com.1password.1password", name: "1Password")
    static let systemSettings = Self(bundleID: "com.apple.systempreferences", name: "System Settings")
    static let lockScreen = Self(bundleID: "com.apple.loginwindow", name: "loginwindow")
    static let thisOne = Self(bundleID: "app.nocthly.Nocthly", name: "Nocthly")
}

/// A pasteboard that remembers what was read from it.
@MainActor
final class FakePasteboard: Pasteboard {
    struct Item: PasteboardItem {
        var types: [String]
        var content: [String: Data]
        let board: FakePasteboard

        func data(for type: String) -> Data? {
            board.reads.append(type)
            board.onRead?()
            return board.isUnreadable ? nil : content[type]
        }
    }

    private(set) var changeCount = 7
    private(set) var content: [[(type: String, data: Data)]] = []
    /// Names that only the whole pasteboard has, as the ones from before there were items.
    private(set) var extraTypes: [String] = []
    private(set) var reads: [String] = []
    var access = PasteboardAccess.allowed
    var isUnreadable = false
    var refusesWriting = false
    var color: PasteColor?
    var onRead: (() -> Void)?

    var types: [String] { content.flatMap { $0.map(\.type) } + extraTypes }

    var items: [any PasteboardItem] {
        content.map { item in
            Item(types: item.map(\.type), content: Dictionary(item.map { ($0.type, $0.data) }) { first, _ in first }, board: self)
        }
    }

    func write(_ payload: ClipPayload, mark: String) -> Bool {
        clear()
        guard !refusesWriting else { return false }
        content = payload.items.map { item in item.representations.map { ($0.type, $0.data) } + [(mark, Data())] }
        return true
    }

    // MARK: Other apps

    func clear() {
        changeCount += 1
        content = []
        extraTypes = []
        color = nil
    }

    /// What an app does after clearing. The count stays the same.
    func fill(_ items: [[String: Data]], extraTypes: [String] = []) {
        content = items.map { item in item.sorted { $0.key < $1.key }.map { ($0.key, $0.value) } }
        self.extraTypes = extraTypes
    }

    func copy(_ items: [[String: Data]], extraTypes: [String] = []) {
        clear()
        fill(items, extraTypes: extraTypes)
    }

    func copy(_ text: String, _ others: [String: String] = [:]) {
        copy([others.merging([PasteType.text: text]) { $1 }.mapValues { Data($0.utf8) }])
    }

    func forgetReads() { reads = [] }
    var text: String? { content.first?.first { $0.type == PasteType.text }.map { String(decoding: $0.data, as: UTF8.self) } }
}

@MainActor
final class FakeWorld: ClipboardWorld {
    var frontApp: Clip.Source? = .mail
    var isSecureInputOn = false
    var idleTime: TimeInterval = 0
    private(set) var opened = 0
    private let broadcaster = AsyncStream.makeStream(of: WorldEvent.self)

    func events() -> AsyncStream<WorldEvent> { broadcaster.stream }
    func openPrivacySettings() { opened += 1 }

    func send(_ event: WorldEvent) { broadcaster.continuation.yield(event) }

    func activate(_ app: Clip.Source?) {
        frontApp = app
        send(.activated(app))
    }
}

/// Time that only goes on when a test says so. On the main actor, as everything else here, so that what wakes up is in line
/// before the test goes on.
@MainActor
final class FakeTime {
    private struct Sleeper {
        var end: Date
        var length: TimeInterval
        var continuation: CheckedContinuation<Void, any Error>
    }

    private let clock = MutexBox(Date(timeIntervalSinceReferenceDate: 800_000_000))
    private var sleepers: [UUID: Sleeper] = [:]
    /// How long each one asked to wait.
    private(set) var waits: [TimeInterval] = []

    var now: Date { clock.withLock { $0 } }
    /// Who is waiting now, by how long.
    var pending: [TimeInterval] { sleepers.values.map(\.length).sorted() }
    var next: Date? { sleepers.values.map(\.end).min() }

    var watchTime: WatchTime {
        WatchTime(now: { [clock] in clock.withLock { $0 } }, sleep: { @MainActor seconds, _ in try await self.sleep(seconds) })
    }

    private func sleep(_ seconds: TimeInterval) async throws {
        try Task.checkCancellation()
        let id = UUID()
        waits.append(seconds)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { sleepers[id] = Sleeper(end: now + seconds, length: seconds, continuation: $0) }
        } onCancel: {
            Task { @MainActor in sleepers.removeValue(forKey: id)?.continuation.resume(throwing: CancellationError()) }
        }
    }

    func go(to date: Date) {
        clock.withLock { $0 = max($0, date) }
        for (id, sleeper) in sleepers where sleeper.end <= now {
            sleepers[id] = nil
            sleeper.continuation.resume()
        }
    }
}

@MainActor
final class MemoryClips: ClipsRepository {
    private struct Entry {
        var clip: Clip
        var payload: ClipPayload
    }

    private var entries: [Entry] = []
    private(set) var prunings: [(before: Date?, limit: Int)] = []
    var onSave: (() -> Void)?
    /// A disk with no room left.
    var isFull = false
    private struct Full: Error {}

    var all: [Clip] { entries.map(\.clip).sorted { $0.copiedAt > $1.copiedAt } }
    var texts: [String] { all.map(\.text) }

    func clips(matching query: String, kind: Clip.Kind?, limit: Int) -> [Clip] { all }
    func clip(id: UUID) -> Clip? { all.first { $0.id == id } }
    func kinds() -> Set<Clip.Kind> { Set(all.map(\.kind)) }

    func save(_ clip: Clip, payload: ClipPayload) throws -> Clip {
        guard !isFull else { throw Full() }
        onSave?()
        var clip = clip
        let same = entries.firstIndex { $0.clip.kind == clip.kind && $0.clip.text == clip.text && (!clip.text.isEmpty || $0.payload == payload) }
        if let same {
            clip.id = entries[same].clip.id
            clip.isPinned = entries[same].clip.isPinned
            entries.remove(at: same)
        }
        entries.append(Entry(clip: clip, payload: payload))
        return clip
    }

    func payload(of id: UUID) -> ClipPayload? { entries.first { $0.clip.id == id }?.payload }
    nonisolated func imageURL(for id: UUID) -> URL? { nil }
    func setPinned(_ isPinned: Bool, id: UUID) {
        if let index = entries.firstIndex(where: { $0.clip.id == id }) { entries[index].clip.isPinned = isPinned }
    }
    func delete(id: UUID) { entries.removeAll { $0.clip.id == id } }
    func prune(copiedBefore date: Date?, keeping limit: Int) { prunings.append((date, limit)) }
    nonisolated func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

/// A Mac with somebody copying things.
@MainActor
final class Desk {
    let clips = MemoryClips(), board = FakePasteboard(), world = FakeWorld(), time = FakeTime()
    let settings = SettingsStore(fileURL: nil)
    let watcher: ClipboardWatcher
    private(set) var status = ClipboardStatus()

    init(isOn: Bool = true, compress: @escaping @Sendable (Data) -> Data? = { _ in nil }) {
        settings.settings.clipboard.isEnabled = isOn
        watcher = ClipboardWatcher(
            clips: clips, settings: settings, pasteboard: board, world: world, time: time.watchTime, app: .thisOne, compress: compress
        )
    }

    var refusal: ClipRefusal.Reason? { status.refusal?.reason }

    func start() async {
        watcher.start()
        await settle()
    }

    /// Lets everybody finish what they can do without time going on.
    func settle() async {
        for _ in 0..<2_000 {
            for _ in 0..<30 { await Task.yield() }
            // It is examining something on another thread, or it did not get to where it waits for its next look.
            let isExamining = watcher.isBusy && !time.pending.contains(ClipboardWatcher.Pace.settling)
            guard isExamining || (watcher.pace != nil && time.pending.isEmpty) else { break }
            try? await Task.sleep(for: .milliseconds(1))
        }
        for await status in watcher.status() {
            self.status = status
            break
        }
    }

    func wait(_ seconds: TimeInterval) async {
        let end = time.now + seconds
        await settle()
        while let next = time.next, next <= end {
            time.go(to: next)
            await settle()
        }
        time.go(to: end)
        await settle()
    }

    /// Somebody copies, and it is noticed.
    func copy(_ text: String, _ others: [String: String] = [:]) async {
        board.copy(text, others)
        await wait(1)
    }
}
