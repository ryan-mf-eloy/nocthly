import Foundation
import Observation

/// The accounts of the agenda, the one that is being added and the answers to invitations, for the screens. All of it goes
/// on while the panel is closed: the person is in System Settings or in the browser.
@MainActor
@Observable
public final class CalendarDesk {
    public enum Phase: Hashable, Sendable {
        case idle
        /// Until an account shows up on the Mac.
        case inSettings
        case signingIn(CalendarAccount.Route)
        /// For a moment.
        case arrived(CalendarAccount)
        /// The person left System Settings and nothing came.
        case nothingCame
        case failed(CalendarAccount.Route, CalendarSignInFailure)
    }

    public private(set) var phase = Phase.idle
    /// `nil` until they were read.
    public private(set) var accounts: [CalendarAccount]?
    private var answers: [CalendarEvent.Invitation: Answer] = [:]
    /// An account arrived. The shell says so when nobody is looking.
    @ObservationIgnored public var onArrival: (CalendarAccount) -> Void = { _ in }

    @ObservationIgnored private let calendar: any CalendarService
    @ObservationIgnored private let own: (any CalendarConnecting)?
    @ObservationIgnored private let permissions: any PermissionsService
    @ObservationIgnored private let heartbeat: Duration
    @ObservationIgnored private let celebration: Duration
    @ObservationIgnored private var task: Task<Void, Never>?

    /// The page of the accounts of the Mac. It is not documented, but Apple's own help opens it by this name.
    public nonisolated static let internetAccounts = URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")

    /// How many heartbeats after System Settings closed an account may still take to arrive, and how many until it opens.
    static let grace = 8
    /// Nothing here runs forever: fifteen minutes.
    static let heartbeatsToGiveUp = 450

    /// - Parameter heartbeat: how often it looks again while the person is in System Settings.
    public nonisolated init(
        _ calendar: any CalendarService, own: (any CalendarConnecting)? = nil, permissions: any PermissionsService,
        heartbeat: Duration = .seconds(2), celebration: Duration = .seconds(2.4)
    ) {
        self.calendar = calendar
        self.own = own
        self.permissions = permissions
        self.heartbeat = heartbeat
        self.celebration = celebration
    }

    /// Where it is possible to sign in without the Mac.
    public var routes: [CalendarAccount.Route] { own?.routes ?? [] }

    public func approvalPage(for route: CalendarAccount.Route) -> URL? { own?.approvalPage(for: route) }

    // MARK: Reading

    /// For `.task` of a screen that shows them: it ends with the task.
    public func watch() async {
        let changes = calendar.changes()
        await look()
        for await _ in changes { await reload() }
    }

    /// Asks every account anew.
    public func look() async {
        await calendar.refresh()
        await reload()
    }

    public func reload() async {
        let found = await calendar.accounts()
        if !Task.isCancelled, found != accounts { accounts = found }
    }

    // MARK: Answering

    private struct Answer {
        var reply: EventReply
        /// What the calendar said when it was given, and still says until it is asked again.
        var old: EventReply?
        var isSending = true
        var failure: String?
        var task: Task<Void, Never>?
    }

    /// What the person just answered, or what the calendar says. `nil` when it cannot be answered here.
    public func reply(to event: CalendarEvent) -> EventReply? {
        guard let answer = answers[event.invitation], answer.failure == nil, event.reply == answer.old else { return event.reply }
        return answer.reply
    }

    public func isSending(_ event: CalendarEvent) -> Bool { answers[event.invitation]?.isSending ?? false }

    /// Why the last answer did not get there.
    public func failure(of event: CalendarEvent) -> String? { answers[event.invitation]?.failure }

    /// It is on screen at once. When it does not get there, what was before comes back.
    public func answer(_ reply: EventReply, to event: CalendarEvent) {
        guard let old = event.reply, reply != self.reply(to: event) else { return }
        // One after the other, or the first could get there last.
        let previous = answers[event.invitation]?.task
        let task = Task {
            await previous?.value
            guard self.answers[event.invitation]?.reply == reply else { return }
            var failure: String?
            do { try await self.calendar.reply(reply, to: event) } catch { failure = error.localizedDescription }
            guard self.answers[event.invitation]?.reply == reply else { return }
            self.answers[event.invitation]?.isSending = false
            self.answers[event.invitation]?.failure = failure
        }
        answers[event.invitation] = Answer(reply: reply, old: old, task: task)
    }

    // MARK: Adding

    /// One is on its way: the person is in System Settings or in the browser.
    public var isAdding: Bool {
        switch phase {
        case .inSettings, .signingIn: true
        case .idle, .arrived, .nothingCame, .failed: false
        }
    }

    /// - Parameter open: opens the page of System Settings.
    public func addToMac(open: (URL) -> Void) {
        guard let page = Self.internetAccounts else { return }
        open(page)
        // Whoever comes back to the button lost sight of System Settings.
        guard phase != .inSettings else { return }
        start(.inSettings) { await self.waitForMac() }
    }

    public func signIn(_ route: CalendarAccount.Route, again accountID: String? = nil) {
        guard let own, phase != .signingIn(route) else { return }
        start(.signingIn(route)) {
            do {
                let id = try await own.signIn(route, again: accountID)
                await self.calendar.forgetProblem(of: id)
                guard !Task.isCancelled else { return }
                await self.reload()
                // One that still does not work says why on its own line.
                guard let account = self.accounts?.first(where: { $0.id == id }), account.problem == nil else { return self.phase = .idle }
                await self.celebrate(account)
            } catch {
                guard !Task.isCancelled else { return }
                self.phase = error is CancellationError ? .idle
                    : .failed(route, error as? CalendarSignInFailure ?? .failed(error.localizedDescription))
            }
        }
    }

    /// The person changed their mind, or read what went wrong.
    public func stop() {
        task?.cancel()
        task = nil
        phase = .idle
    }

    public func remove(_ account: CalendarAccount) async throws {
        try await own?.remove(account.id)
        await reload()
    }

    public func check(calendar address: String, of account: CalendarAccount) async throws {
        try await own?.check(calendar: address, of: account.id)
    }

    /// The calendars of an account are others now.
    public func readAgain(_ account: CalendarAccount) async {
        await calendar.refresh()
        await calendar.forgetProblem(of: account.id)
        await reload()
    }

    private func start(_ phase: Phase, _ work: @escaping @MainActor () async -> Void) {
        task?.cancel()
        self.phase = phase
        task = Task { await work() }
    }

    private func waitForMac() async {
        let changes = calendar.changes()
        let before = Set(await calendar.accounts().map(\.id))
        let (beats, beat) = AsyncStream.makeStream(of: Bool.self, bufferingPolicy: .bufferingNewest(1))
        let clock = Task { [heartbeat] in
            while !Task.isCancelled {
                try? await Task.sleep(for: heartbeat)
                beat.yield(true)
            }
        }
        let listener = Task { for await _ in changes { beat.yield(false) } }
        defer {
            clock.cancel()
            listener.cancel()
        }
        var count = 0, absences = 0
        for await isTime in beats {
            if isTime { await calendar.refreshMac() }
            let found = await calendar.accounts()
            guard !Task.isCancelled else { return }
            if found != accounts { accounts = found }
            if let account = found.first(where: { !before.contains($0.id) }) { return await celebrate(account) }
            guard isTime else { continue }
            count += 1
            absences = await permissions.isInSettings() ? 0 : absences + 1
            guard !Task.isCancelled else { return }
            if absences >= Self.grace || count >= Self.heartbeatsToGiveUp { return phase = .nothingCame }
        }
    }

    private func celebrate(_ account: CalendarAccount) async {
        phase = .arrived(account)
        onArrival(account)
        try? await Task.sleep(for: celebration)
        if !Task.isCancelled { phase = .idle }
    }
}
