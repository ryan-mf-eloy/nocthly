import Foundation
import NocthlyCore
import NocthlyDemo

/// Accounts of nobody, and a sign-in that ends as it is told to.
final nonisolated class SampleCalendars: CalendarConnecting {
    let routes: [CalendarAccount.Route]
    let calendar: DemoCalendar
    private let answer: @Sendable () async throws -> Void

    init(
        routes: [CalendarAccount.Route] = [.google, .outlook], accounts: [CalendarAccount] = DemoData.calendars,
        answer: @escaping @Sendable () async throws -> Void = {}
    ) {
        self.routes = routes
        self.answer = answer
        calendar = DemoCalendar([], accounts: accounts)
    }

    func signIn(_ route: CalendarAccount.Route, again accountID: String?) async throws -> String {
        try await answer()
        // By the protocol: called on the type itself, `await` picks the default of the protocol, which has none.
        let calendar: any CalendarService = calendar
        return await calendar.accounts().first { $0.route == route }?.id ?? ""
    }

    func approvalPage(for route: CalendarAccount.Route) -> URL? { route == .outlook ? URL(string: "https://example.com/approve") : nil }
    func remove(_ accountID: String) {}
    func removeAll() {}

    /// An account of Google with what others share: one that came by its address, one that only tells the hours and one that stopped coming.
    static var shared: [CalendarAccount] {
        [CalendarAccount(id: "google", route: .google, serviceID: "google-calendar", name: "luiza@example.com", calendars: [
            .init(id: "google/luiza@example.com", name: "luiza@example.com", colorHex: "#039BE5"),
            .init(id: "google/team", name: L("Time de produto", "Product team"), colorHex: "#33B679"),
            .init(id: "google/theo@example.com", name: "Theo Ramos", colorHex: "#8E24AA", isAdded: true),
            .init(id: "google/marina@example.com", name: "Marina Alves", colorHex: "#E67C73", showsOnlyBusy: true),
            .init(id: "google/sales", name: L("Vendas", "Sales"), colorHex: "#F6BF26", problem: "Not found"),
        ])]
    }

    static var expired: [CalendarAccount] {
        var accounts = DemoData.calendars
        accounts[1].problem = L("O login expirou. Entre de novo.", "The sign-in expired. Sign in again.")
        return accounts
    }
}

struct SamplePermissions: PermissionsService {
    var calendar = PermissionStatus.granted
    func status(of kind: PermissionKind) -> PermissionStatus { kind == .calendar ? calendar : .notDetermined }
    func request(_ kind: PermissionKind) -> PermissionStatus { .granted }
    func openSettings(for kind: PermissionKind) {}
}
