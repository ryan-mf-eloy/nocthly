import Foundation

/// The accounts that are signed in to here, without those of the Mac.
public protocol CalendarConnecting: Sendable {
    /// Where this copy of the app can sign in. It has to be registered with Google and with Microsoft, and what it is not
    /// registered with is not offered.
    var routes: [CalendarAccount.Route] { get }
    /// Opens the browser, and returns when the account is here. Cancelling the task gives up.
    /// - Parameter accountID: one that is here and needs the person again.
    /// - Returns: the `id` of the account.
    func signIn(_ route: CalendarAccount.Route, again accountID: String?) async throws -> String
    /// Where whoever runs the accounts of a company lets the app in, to be sent to them. `nil` when the service has no such page.
    func approvalPage(for route: CalendarAccount.Route) -> URL?
    func remove(_ accountID: String) async throws
    func removeAll() async throws
    /// Reads a calendar that somebody shares with a Google account and that is not in its list, to know that it can be read.
    /// The address is for `AppSettings.Calendars.added`.
    func check(calendar address: String, of accountID: String) async throws
}

extension CalendarConnecting {
    public func approvalPage(for route: CalendarAccount.Route) -> URL? { nil }
    public func check(calendar address: String, of accountID: String) async throws { throw CocoaError(.featureUnsupported) }
}

/// Why nobody could sign in, in words for the person.
public enum CalendarSignInFailure: LocalizedError, Hashable, Sendable {
    /// Only whoever runs the accounts of the company can let the app in.
    case needsAdministrator
    case refused
    case timedOut
    case offline
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .needsAdministrator:
            L("A sua empresa precisa liberar o Nocthly antes. Mande o link para quem cuida das contas.",
              "Your company has to allow Nocthly first. Send the link to whoever runs its accounts.")
        case .refused: L("Você não deu acesso à agenda. Nada foi conectado.", "You gave no access to the calendar. Nothing was connected.")
        case .timedOut: L("O login não foi concluído a tempo.", "The sign-in was not finished in time.")
        case .offline: L("Sem internet agora. Tente de novo quando ela voltar.", "You are offline. Try again when you are back.")
        case .failed(let reason): reason
        }
    }
}

/// An account that was signed in to here and is not a connection. Its tokens are in the `SecretStore`.
public struct SavedCalendarAccount: Hashable, Identifiable, Sendable {
    public var id: UUID
    public var route: CalendarAccount.Route
    /// Its address.
    public var name: String

    public init(id: UUID = UUID(), route: CalendarAccount.Route, name: String) {
        self.id = id
        self.route = route
        self.name = name
    }
}

public protocol CalendarAccountsRepository: Sendable {
    /// In the order they were added.
    func accounts() async throws -> [SavedCalendarAccount]
    func save(_ account: SavedCalendarAccount) async throws
    func delete(id: UUID) async throws
}
