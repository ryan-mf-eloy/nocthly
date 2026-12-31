import Foundation
import Testing
@testable import NocthlyCore

private final class Agenda: CalendarService {
    let all: MutexBox<[CalendarAccount]>
    let refreshes = MutexBox(0)
    /// Of the accounts of the Mac alone.
    let macRefreshes = MutexBox(0)
    private let broadcaster = ChangeBroadcaster<Void>()
    init(_ all: CalendarAccount...) { self.all = MutexBox(all) }
    func events(from start: Date, to end: Date) -> [CalendarEvent] { [] }
    func changes() -> AsyncStream<Void> { broadcaster.stream() }
    func addReminder(title: String, notes: String?, due: Date?) {}
    func accounts() -> [CalendarAccount] { all.withLock { $0 } }
    func refresh() { refreshes.withLock { $0 += 1 } }
    func refreshMac() { macRefreshes.withLock { $0 += 1 } }
    func forgetProblem(of accountID: String) {
        all.withLock { all in for index in all.indices where all[index].id == accountID && all[index].problem == Self.passing { all[index].problem = nil } }
    }
    static let passing = "The sign-in expired"
    let replies = MutexBox<[EventReply]>([])
    let refusal = MutexBox<CalendarFailure?>(nil)
    func reply(_ reply: EventReply, to event: CalendarEvent) throws {
        replies.withLock { $0.append(reply) }
        if let refusal = refusal.withLock({ $0 }) { throw refusal }
    }
    func add(_ account: CalendarAccount, silently: Bool = false) {
        all.withLock { $0.append(account) }
        if !silently { broadcaster.send(()) }
    }
}

private struct Settings: PermissionsService {
    let isOpen: MutexBox<Bool>
    func status(of kind: PermissionKind) -> PermissionStatus { .granted }
    func request(_ kind: PermissionKind) -> PermissionStatus { .granted }
    func openSettings(for kind: PermissionKind) {}
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
    func isInSettings() -> Bool { isOpen.withLock { $0 } }
}

private final class Door: CalendarConnecting {
    let routes: [CalendarAccount.Route] = [.outlook]
    let result: MutexBox<Result<String, any Error>>
    let asked = MutexBox<[String?]>([])
    let onSignIn: @Sendable () -> Void
    init(_ result: Result<String, any Error>, onSignIn: @escaping @Sendable () -> Void = {}) {
        self.result = MutexBox(result)
        self.onSignIn = onSignIn
    }
    func signIn(_ route: CalendarAccount.Route, again accountID: String?) throws -> String {
        asked.withLock { $0.append(accountID) }
        onSignIn()
        return try result.withLock { $0 }.get()
    }
    func remove(_ accountID: String) {}
    func removeAll() {}
}

private func account(_ id: String, _ route: CalendarAccount.Route = .mac) -> CalendarAccount {
    CalendarAccount(id: id, route: route, name: "\(id)@example.com", calendars: [.init(id: "\(id)/1", name: "Work", colorHex: "#FFFFFF")])
}

@MainActor @Suite struct CalendarDeskTests {
    private func desk(_ agenda: Agenda, own: Door? = nil, isInSettings: Bool = true) -> CalendarDesk {
        CalendarDesk(
            agenda, own: own, permissions: Settings(isOpen: MutexBox(isInSettings)), heartbeat: .milliseconds(2), celebration: .milliseconds(1)
        )
    }

    /// Either macOS tells, or the next look finds it.
    @Test(arguments: [false, true]) func anAccountAddedToTheMacIsNoticed(silently: Bool) async throws {
        let agenda = Agenda(account("a")), desk = desk(agenda)
        var opened: [URL] = [], arrived: [String] = []
        desk.onArrival = { arrived.append($0.id) }
        desk.addToMac { opened.append($0) }
        #expect(desk.phase == .inSettings)
        #expect(opened.first?.absoluteString.hasSuffix("com.apple.Internet-Accounts-Settings.extension") == true)
        // It has looked at what was there before.
        try await until { agenda.macRefreshes.withLock { $0 } > 2 }
        #expect(agenda.refreshes.withLock { $0 } == 0, "Google and Microsoft have nothing to do with it")
        #expect(arrived.isEmpty)
        agenda.add(account("b"), silently: silently)
        try await until { desk.phase == .idle }
        #expect(arrived == ["b"])
        #expect(desk.accounts?.map(\.id) == ["a", "b"])
    }

    @Test func leavingSystemSettingsWithoutAnAccountSaysSo() async throws {
        let desk = desk(Agenda(account("a")), isInSettings: false)
        desk.addToMac { _ in }
        try await until { desk.phase != .inSettings }
        #expect(desk.phase == .nothingCame)
        desk.stop()
        #expect(desk.phase == .idle)
    }

    @Test func aSignInShowsTheNewAccount() async throws {
        let agenda = Agenda(), desk = desk(agenda, own: Door(.success("o")) { agenda.add(account("o", .outlook)) })
        #expect(desk.routes == [.outlook])
        var arrived: [String] = []
        desk.onArrival = { arrived.append($0.id) }
        desk.signIn(.outlook)
        #expect(desk.phase == .signingIn(.outlook))
        try await until { desk.phase == .idle }
        #expect(arrived == ["o"])
    }

    @Test func signingInAgainBringsAnExpiredAccountBack() async throws {
        var expired = account("o", .outlook)
        expired.problem = Agenda.passing
        let desk = desk(Agenda(expired), own: Door(.success("o")))
        var arrived: [String] = []
        desk.onArrival = { arrived.append($0.id) }
        desk.signIn(.outlook, again: "o")
        try await until { desk.phase == .idle }
        #expect(arrived == ["o"] && desk.accounts?.first?.problem == nil)
    }

    @Test func aSignInThatChangedNothingIsNotCelebrated() async throws {
        var broken = account("o", .outlook)
        broken.problem = "It is off"
        let agenda = Agenda(broken), desk = desk(agenda, own: Door(.success("o")))
        var arrived: [String] = []
        desk.onArrival = { arrived.append($0.id) }
        desk.signIn(.outlook, again: "o")
        try await until { desk.phase == .idle }
        #expect(arrived.isEmpty && desk.accounts?.first?.problem == "It is off")
    }

    @Test func aSignInThatFailedStaysUntilItIsRead() async throws {
        let door = Door(.failure(CalendarSignInFailure.needsAdministrator)), desk = desk(Agenda(), own: door)
        desk.signIn(.outlook, again: "o")
        try await until { desk.phase != .signingIn(.outlook) }
        #expect(desk.phase == .failed(.outlook, .needsAdministrator))
        #expect(door.asked.withLock { $0 } == ["o"])

        door.result.withLock { $0 = .failure(CancellationError()) }
        desk.signIn(.outlook)
        try await until { desk.phase != .signingIn(.outlook) }
        #expect(desk.phase == .idle)
    }

    @Test func anAnswerIsShownAtOnceAndUntilTheCalendarSaysTheSame() async throws {
        let agenda = Agenda(), desk = desk(agenda)
        var event = CalendarEvent(id: "e", title: "", start: .now, end: .now, reply: .pending)
        #expect(desk.reply(to: event) == .pending)
        desk.answer(.accepted, to: event)
        #expect(desk.reply(to: event) == .accepted && desk.isSending(event))
        // The last one is the one that counts, and it gets there last.
        desk.answer(.tentative, to: event)
        try await until { !desk.isSending(event) }
        #expect(agenda.replies.withLock { $0.last } == .tentative)
        #expect(desk.reply(to: event) == .tentative)
        // Changed somewhere else later on.
        event.reply = .declined
        #expect(desk.reply(to: event) == .declined)
        // What nobody can answer here stays as it is.
        event.reply = nil
        desk.answer(.accepted, to: event)
        #expect(desk.reply(to: event) == nil)
    }

    /// Google gives both copies of a meeting the same id.
    @Test func eachAccountHasItsOwnAnswer() async throws {
        let desk = desk(Agenda())
        let ana = CalendarEvent(id: "e", title: "", start: .now, end: .now, accountID: "ana", reply: .pending)
        var bia = ana
        bia.accountID = "bia"
        desk.answer(.declined, to: ana)
        #expect(desk.reply(to: ana) == .declined && desk.reply(to: bia) == .pending && !desk.isSending(bia))
        desk.answer(.declined, to: bia)
        #expect(desk.isSending(bia))
        try await until { !desk.isSending(ana) && !desk.isSending(bia) }
    }

    @Test func anAnswerThatFailedPutsTheOldOneBackAndSaysWhy() async throws {
        let agenda = Agenda(), desk = desk(agenda), event = CalendarEvent(id: "e", title: "", start: .now, end: .now, reply: .accepted)
        agenda.refusal.withLock { $0 = .tooSlow }
        desk.answer(.declined, to: event)
        try await until { !desk.isSending(event) }
        #expect(desk.reply(to: event) == .accepted)
        #expect(desk.failure(of: event) == CalendarFailure.tooSlow.errorDescription)

        agenda.refusal.withLock { $0 = nil }
        desk.answer(.declined, to: event)
        #expect(desk.failure(of: event) == nil)
        try await until { !desk.isSending(event) }
        #expect(desk.reply(to: event) == .declined)
    }

    @Test func thePageOfTheMacHasAnotherAddress() throws {
        let page = try #require(CalendarDesk.internetAccounts)
        #expect(PrivacyPage.alternatives(to: page).map(\.absoluteString) == [
            "x-apple.systempreferences:com.apple.preferences.internetaccounts", "x-apple.systempreferences:",
        ])
    }
}
