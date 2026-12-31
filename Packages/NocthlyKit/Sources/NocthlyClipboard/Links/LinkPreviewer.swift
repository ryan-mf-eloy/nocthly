import Foundation
import NocthlyCore

/// Asks for what is on screen, a few at a time and each link once. What a site said is kept with the clip.
public actor LinkPreviewer: LinkPreviewing {
    static let atOnce = 3
    /// Before asking again a site that did not answer.
    static let pause: TimeInterval = 600

    /// Left in the very moment a tile goes away, so that nothing it was waiting for begins meanwhile.
    private final class Request: Sendable {
        let task: Task<LinkPreview?, Never>
        private let count = MutexBox(1)

        init(_ task: Task<LinkPreview?, Never>) { self.task = task }

        var listeners: Int { count.withLock { $0 } }

        /// `false` when everybody had left, and it is ending.
        func join() -> Bool {
            count.withLock { count in
                guard count > 0 else { return false }
                count += 1
                return true
            }
        }

        /// When nobody else waits, the site is left alone.
        func leave() {
            let isLast = count.withLock { count in
                count -= 1
                return count == 0
            }
            if isLast { task.cancel() }
        }
    }

    private let previews: any LinkPreviewsRepository
    private let settings: @Sendable () -> AppSettings
    private let updates: @Sendable () -> AsyncStream<AppSettings>
    private let fetcher: LinkFetcher
    private let now: @Sendable () -> Date

    private var running: [UUID: Request] = [:]
    private var failures: [UUID: Date] = [:]
    private var busy = 0
    private var queue: [(id: UUID, turn: CheckedContinuation<Bool, Never>)] = []

    /// - Parameters:
    ///   - settings: how they are right now.
    ///   - updates: says when they change. It is only listened to while a site is being asked.
    init(
        previews: any LinkPreviewsRepository, settings: @escaping @Sendable () -> AppSettings, updates: @escaping @Sendable () -> AsyncStream<AppSettings>,
        fetcher: LinkFetcher, now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.previews = previews
        self.settings = settings
        self.updates = updates
        self.fetcher = fetcher
        self.now = now
    }

    // MARK: What is known

    public func saved(for clips: [Clip]) async -> [UUID: LinkPreview] {
        guard settings().clipboard.previewsLinks else { return [:] }
        let links = clips.filter { $0.kind == .link }
        var saved = (try? await previews.previews(of: links.map(\.id))) ?? [:]
        for link in links where saved[link.id] == nil && LinkAddress(page: link.text) == nil { saved[link.id] = LinkPreview() }
        return saved
    }

    // MARK: Asking

    public func preview(of clip: Clip) async -> LinkPreview? {
        guard isAllowed(clip), let address = LinkAddress(page: clip.text) else { return nil }
        let request: Request
        if let current = running[clip.id], current.join() {
            request = current
        } else {
            request = Request(Task { await ask(address, of: clip) })
            running[clip.id] = request
        }
        return await withTaskCancellationHandler {
            await request.task.value
        } onCancel: {
            request.leave()
        }
    }

    /// How many wait for the site of a clip.
    func listeners(of id: UUID) -> Int { running[id]?.listeners ?? 0 }

    private func ask(_ address: LinkAddress, of clip: Clip) async -> LinkPreview? {
        let task = running[clip.id]?.task
        defer { if running[clip.id]?.task == task { running[clip.id] = nil } }
        // Without knowing whether it was asked before, it is not asked.
        guard let known = try? await previews.previews(of: [clip.id]) else { return nil }
        if let known = known[clip.id] { return known.isEmpty ? nil : known }
        if let failure = failures[clip.id], now().timeIntervalSince(failure) < Self.pause { return nil }

        guard await takeTurn() else { return nil }
        defer { passTurn() }
        guard !Task.isCancelled, isAllowed(clip), let answer = await answer(from: address, of: clip), isAllowed(clip), !Task.isCancelled else { return nil }
        switch answer {
        case .page(let preview, let picture):
            return try? await previews.save(preview, picture: picture, of: clip.id)
        case .nothing:
            _ = try? await previews.save(LinkPreview(), picture: nil, of: clip.id)
            return nil
        case .unreachable:
            failures = failures.filter { now().timeIntervalSince($0.value) < Self.pause }
            failures[clip.id] = now()
            return nil
        }
    }

    /// `nil` as soon as the person turns this off, pauses the history or leaves the app out.
    private func answer(from address: LinkAddress, of clip: Clip) async -> LinkFetcher.Answer? {
        await withTaskGroup(of: LinkFetcher.Answer?.self) { [fetcher, updates, settings, now] group in
            let changes = updates()
            group.addTask { try? await fetcher.ask(address) }
            group.addTask {
                // It may have changed right before anybody listened.
                guard Self.isAllowed(clip, settings().clipboard, now: now()) else { return nil }
                for await _ in changes where !Self.isAllowed(clip, settings().clipboard, now: now()) { return nil }
                // Nobody can change them any more. This is longer than any site is waited for.
                try? await Task.sleep(for: .seconds(60))
                return nil
            }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
    }

    // MARK: Rules

    private func isAllowed(_ clip: Clip) -> Bool { Self.isAllowed(clip, settings().clipboard, now: now()) }

    static func isAllowed(_ clip: Clip, _ settings: AppSettings.Clipboard, now: Date) -> Bool {
        guard clip.kind == .link, settings.isEnabled, settings.previewsLinks, !(settings.pausedUntil.map { $0 > now } ?? false) else { return false }
        guard let app = clip.source?.bundleID else { return true }
        return !settings.excludedApps.contains(app) && PasswordApps.name(of: app) == nil
    }

    // MARK: Turns

    /// `false` when nobody waits for it any more.
    private func takeTurn() async -> Bool {
        guard busy >= Self.atOnce else {
            busy += 1
            return true
        }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { turn in
                if Task.isCancelled { turn.resume(returning: false) } else { queue.append((id, turn)) }
            }
        } onCancel: {
            Task { await giveUp(id) }
        }
    }

    private func giveUp(_ id: UUID) {
        guard let place = queue.firstIndex(where: { $0.id == id }) else { return }
        queue.remove(at: place).turn.resume(returning: false)
    }

    private func passTurn() {
        if queue.isEmpty { busy -= 1 } else { queue.removeFirst().turn.resume(returning: true) }
    }
}
