import Foundation
import Testing
@testable import NocthlyCore

private final class Agenda: CalendarService {
    let all: MutexBox<[CalendarAccount]>
    let refreshes = MutexBox(0)
    private let broadcaster = ChangeBroadcaster<Void>()
    init(_ all: CalendarAccount...) { self.all = MutexBox(all) }
    func events(from start: Date, to end: Date) -> [CalendarEvent] { [] }
    func changes() -> AsyncStream<Void> { broadcaster.stream() }
    func addReminder(title: String, notes: String?, due: Date?) {}
    func accounts() -> [CalendarAccount] { all.withLock { $0 } }
    func refresh() { refreshes.withLock { $0 += 1 } }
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
        try await until { agenda.refreshes.withLock { $0 } > 2 }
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

    @Test func aSignInThatFailedStaysUntilItIsRead() async throws {
        let page = URL(string: "https://example.com/approve")
        let door = Door(.failure(CalendarSignInFailure.needsAdministrator(page: page))), desk = desk(Agenda(), own: door)
        desk.signIn(.outlook, again: "o")
        try await until { desk.phase != .signingIn(.outlook) }
        #expect(desk.phase == .failed(.outlook, .needsAdministrator(page: page)))
        #expect(door.asked.withLock { $0 } == ["o"])

        door.result.withLock { $0 = .failure(CancellationError()) }
        desk.signIn(.outlook)
        try await until { desk.phase != .signingIn(.outlook) }
        #expect(desk.phase == .idle)
    }

    @Test func thePageOfTheMacHasAnotherAddress() throws {
        let page = try #require(CalendarDesk.internetAccounts)
        #expect(PrivacyPage.alternatives(to: page).map(\.absoluteString) == [
            "x-apple.systempreferences:com.apple.preferences.internetaccounts", "x-apple.systempreferences:",
        ])
    }
}
