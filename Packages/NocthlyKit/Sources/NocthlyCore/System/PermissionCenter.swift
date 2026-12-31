import Foundation
import Observation

/// Asks for permissions, one at a time, and keeps what every screen shows about them in step.
///
///     Button("Permitir") { Task { if await services.permissionCenter.ask(.microphone, .systemAudio) { start() } } }
///
/// `ask` returns when it is settled, also when that took a visit to System Settings, so what the person was doing goes
/// on by itself.
@MainActor
@Observable
public final class PermissionCenter {
    /// What is being asked for now.
    public struct Request: Hashable, Sendable {
        /// All of them, in the order they are asked.
        public var kinds: [PermissionKind]
        public var current: PermissionKind
    }

    public private(set) var request: Request?
    private var phases: [PermissionKind: PermissionPhase] = [:]

    @ObservationIgnored let service: any PermissionsService
    @ObservationIgnored private let heartbeat: Duration
    @ObservationIgnored private var running: (kinds: [PermissionKind], task: Task<Bool, Never>)?
    @ObservationIgnored private var isStopping = false
    /// Wakes the wait up before the next heartbeat.
    @ObservationIgnored private var wake: AsyncStream<Beat>.Continuation?

    private enum Beat { case time, change }

    /// How many heartbeats without System Settings mean the person left it. They are longer until it first shows up.
    static let absencesToLeave = 3, absencesToArrive = 12
    /// Nobody needs this long to turn on a switch, and nothing here runs forever.
    static let heartbeatsToGiveUp = 600

    /// - Parameter heartbeat: how often it looks again while the person is in System Settings.
    public nonisolated init(_ service: any PermissionsService, heartbeat: Duration = .seconds(1)) {
        // Whoever puts back what they read from `AppServices.permissions` does not wrap it twice.
        self.service = (service as? GuidedPermissions)?.center.service ?? service
        self.heartbeat = heartbeat
    }

    // MARK: - Reading

    public func phase(of kind: PermissionKind) -> PermissionPhase { phases[kind] ?? .idle }

    /// Of a feature that needs all of them: of the first that is missing.
    public func phase(of kinds: [PermissionKind]) -> PermissionPhase {
        kinds.lazy.map(phase(of:)).first { !$0.isGranted } ?? .granted
    }

    /// Whether it was looked at. Before that, `idle` only means that nobody knows.
    public func isKnown(_ kind: PermissionKind) -> Bool { phases[kind] != nil }

    /// Looks at them silently.
    public func refresh(_ kinds: [PermissionKind] = PermissionKind.allCases) async {
        for kind in kinds {
            let status = await service.status(of: kind)
            guard !Task.isCancelled else { return }
            apply(.read(status), to: kind)
        }
    }

    /// Keeps them up to date with System Settings. For `.task` of a screen that shows them: it ends with the task.
    public func watch(_ kinds: [PermissionKind] = PermissionKind.allCases) async {
        // Before the first look, or a switch flipped during it is missed.
        let changes = service.changes()
        await refresh(kinds)
        for await _ in changes {
            guard !Task.isCancelled else { return }
            await refresh(kinds)
        }
    }

    // MARK: - Asking

    /// Asks for each one in turn and stops at the first that is not given.
    /// - Returns: whether all of them were.
    @discardableResult
    public func ask(_ kinds: PermissionKind...) async -> Bool { await ask(kinds, inSettings: false) }

    @discardableResult
    public func ask(_ kinds: [PermissionKind]) async -> Bool { await ask(kinds, inSettings: false) }

    /// Goes to the switch in System Settings, with the guide when it is off.
    public func openSettings(for kind: PermissionKind) {
        Task { await ask([kind], inSettings: true) }
    }

    /// The person changed their mind. A question of macOS stays until it is answered.
    public func stopWaiting() {
        guard running != nil else { return }
        isStopping = true
        wake?.yield(.change)
    }

    private func ask(_ kinds: [PermissionKind], inSettings: Bool) async -> Bool {
        while let running {
            if running.kinds == kinds {
                // The person asks again because they lost sight of System Settings.
                if let current = request?.current, phase(of: current) == .waiting { await service.openSettings(for: current) }
                return await running.task.value
            }
            stopWaiting()
            _ = await running.task.value
        }
        isStopping = false
        // On its own: the screen that asked goes away while macOS asks, and takes its tasks with it.
        let task = Task { await run(kinds, inSettings: inSettings) }
        running = (kinds, task)
        return await task.value
    }

    private func run(_ kinds: [PermissionKind], inSettings: Bool) async -> Bool {
        defer {
            request = nil
            running = nil
        }
        for kind in kinds {
            request = Request(kinds: kinds, current: kind)
            await resolve(kind, inSettings: inSettings)
            guard phase(of: kind).isGranted, !isStopping else { return false }
        }
        return true
    }

    private func resolve(_ kind: PermissionKind, inSettings: Bool) async {
        let wasBlocked = phase(of: kind) == .blocked(.denied)
        let status = await service.status(of: kind)
        if status == .granted {
            apply(.read(status), to: kind)
            if inSettings { await service.openSettings(for: kind) }
        } else if inSettings || wasBlocked || (status == .denied && !kind.isSwitchedInSettings) {
            await service.openSettings(for: kind)
            await wait(for: kind)
        } else {
            apply(.asked, to: kind)
            let answer = await service.request(kind)
            if answer == .granted {
                await grant(kind)
            } else if kind.isSwitchedInSettings, await service.isInSettings() {
                await wait(for: kind)
            } else {
                apply(.answered(answer), to: kind)
            }
        }
    }

    /// Until it is on, or the person leaves System Settings. macOS tells about a change when it feels like it, so this
    /// also looks once per heartbeat.
    private func wait(for kind: PermissionKind) async {
        apply(.sentToSettings, to: kind)
        // Stopped while macOS still had its question up.
        guard !isStopping else { return apply(.left, to: kind) }
        let (beats, beat) = AsyncStream.makeStream(of: Beat.self, bufferingPolicy: .bufferingNewest(1))
        wake = beat
        let clock = Task { [heartbeat] in
            while !Task.isCancelled {
                try? await Task.sleep(for: heartbeat)
                beat.yield(.time)
            }
        }
        let listener = Task { [service] in for await _ in service.changes() { beat.yield(.change) } }
        defer {
            wake = nil
            clock.cancel()
            listener.cancel()
        }
        var count = 0, absences = 0, hasArrived = false
        for await beat in beats {
            if isStopping { break }
            if await service.status(of: kind) == .granted {
                await grant(kind)
                // With a restart ahead, macOS has its own question open there.
                if phase(of: kind).isGranted { putSettingsAway() }
                return
            }
            let isThere = await service.isInSettings()
            if isThere {
                hasArrived = true
                absences = 0
            }
            guard beat == .time else { continue }
            count += 1
            if !isThere { absences += 1 }
            if absences >= (hasArrived ? Self.absencesToLeave : Self.absencesToArrive) || count >= Self.heartbeatsToGiveUp { break }
        }
        apply(.left, to: kind)
    }

    /// After a moment to see the switch on.
    private func putSettingsAway() {
        Task { [service] in
            try? await Task.sleep(for: .milliseconds(800))
            await service.closeSettings()
        }
    }

    private func grant(_ kind: PermissionKind) async {
        let isTooEarly = await service.needsReopening(for: kind)
        apply(isTooEarly ? .reopeningNeeded : .answered(.granted), to: kind)
    }

    private func apply(_ event: PermissionEvent, to kind: PermissionKind) {
        let old = phases[kind], new = (old ?? .idle).after(event)
        if old != new { phases[kind] = new }
    }
}

/// The service as `AppServices` hands it out. Whoever asks it directly still goes through the one flow, so the guide
/// comes up and every screen follows.
struct GuidedPermissions: PermissionsService {
    let center: PermissionCenter

    func status(of kind: PermissionKind) async -> PermissionStatus { await center.service.status(of: kind) }

    func request(_ kind: PermissionKind) async -> PermissionStatus {
        await center.ask([kind])
        return await center.phase(of: kind).status
    }

    func openSettings(for kind: PermissionKind) async { await center.openSettings(for: kind) }
    func changes() -> AsyncStream<Void> { center.service.changes() }
    func isInSettings() async -> Bool { await center.service.isInSettings() }
    func closeSettings() async { await center.service.closeSettings() }
    func needsReopening(for kind: PermissionKind) async -> Bool { await center.service.needsReopening(for: kind) }
}
