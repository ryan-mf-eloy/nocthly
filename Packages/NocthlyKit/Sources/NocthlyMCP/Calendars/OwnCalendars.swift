import Foundation
import NocthlyCore

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What this copy of the app is called at Google and Microsoft. Whoever builds it registers it, as docs/AGENDAS.md says.
public struct CalendarRegistration: Sendable {
    public var google: String
    /// Google gives one to apps of the desktop and does not count on it being a secret:
    /// https://developers.google.com/identity/protocols/oauth2#installed
    public var googleSecret: String
    public var microsoft: String

    public init(google: String = "", googleSecret: String = "", microsoft: String = "") {
        self.google = google
        self.googleSecret = googleSecret
        self.microsoft = microsoft
    }

    /// From the `Info.plist` of the app.
    public init(info: [String: Any]) {
        func value(_ key: String) -> String { ServiceRegistration.value(key, in: info) }
        self.init(google: value("NocthlyGoogleClientID"), googleSecret: value("NocthlyGoogleClientSecret"), microsoft: value("NocthlyMicrosoftClientID"))
    }
}

/// The accounts of the agenda that are signed in to here. One of Google is a connection like the others; one of Microsoft
/// belongs only to the agenda.
public actor OwnCalendars: CalendarSources, CalendarConnecting {
    public nonisolated let routes: [CalendarAccount.Route]

    private let registration: CalendarRegistration
    private let connections: any ConnectionManaging
    private let repository: any CalendarAccountsRepository
    private let secrets: any SecretStore
    private let microsoft: MicrosoftSignIn
    private nonisolated let google: GoogleCalendars
    private nonisolated let broadcaster = ChangeBroadcaster<Void>()

    private var accounts: [(saved: SavedCalendarAccount, source: MicrosoftCalendar)] = []
    private var loading: Task<[SavedCalendarAccount], any Error>?
    private var isLoaded = false

    /// - Parameter openURL: opens the sign-in page in the default browser.
    /// - Parameter added: `AppSettings.Calendars.added` of an account.
    public init(
        registration: CalendarRegistration, connections: any ConnectionManaging, repository: any CalendarAccountsRepository, secrets: any SecretStore,
        openURL: @escaping @Sendable (URL) async -> Void, added: @escaping @Sendable (String) -> [String] = { _ in [] }
    ) {
        self.init(registration: registration, connections: connections, repository: repository, secrets: secrets, openURL: openURL, added: added, send: Web.send)
    }

    init(
        registration: CalendarRegistration, connections: any ConnectionManaging, repository: any CalendarAccountsRepository, secrets: any SecretStore,
        openURL: @escaping @Sendable (URL) async -> Void, added: @escaping @Sendable (String) -> [String] = { _ in [] }, send: @escaping WebSend
    ) {
        self.registration = registration
        self.connections = connections
        self.repository = repository
        self.secrets = secrets
        routes = (registration.google.isEmpty ? [] : [.google]) + (registration.microsoft.isEmpty ? [] : [.outlook])
        microsoft = MicrosoftSignIn(clientID: registration.microsoft, send: send, openURL: openURL)
        google = GoogleCalendars(connections: connections, added: added)
    }

    // MARK: Sources

    public func sources() async -> [any CalendarSource] {
        try? await load()
        return await google.sources() + accounts.map(\.source)
    }

    public nonisolated func changes() -> AsyncStream<Void> {
        let streams = [google.changes(), broadcaster.stream()]
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let tasks = streams.map { stream in Task { for await _ in stream { continuation.yield() } } }
            continuation.onTermination = { _ in for task in tasks { task.cancel() } }
        }
    }

    /// What is asked next is asked anew. Nothing is asked here.
    public func refresh() async {
        await google.refresh()
        for account in accounts { await account.source.forget() }
    }

    private func load() async throws {
        guard !isLoaded else { return }
        let task = loading ?? Task { [repository] in try await repository.accounts() }
        loading = task
        defer { loading = nil }
        let saved = try await task.value
        guard !isLoaded else { return }
        isLoaded = true
        accounts = saved.filter { $0.route == .outlook }.map { ($0, source($0)) }
    }

    private func source(_ account: SavedCalendarAccount) -> MicrosoftCalendar { MicrosoftCalendar(account, signIn: microsoft, secrets: secrets) }

    // MARK: Signing in

    public nonisolated func approvalPage(for route: CalendarAccount.Route) -> URL? { route == .outlook ? microsoft.approvalPage : nil }

    public func signIn(_ route: CalendarAccount.Route, again accountID: String?) async throws -> String {
        switch route {
        case .google: try await signInToGoogle(again: accountID.flatMap(UUID.init(uuidString:)))
        case .outlook: try await signInToMicrosoft(again: accountID)
        case .mac: throw CocoaError(.featureUnsupported)
        }
    }

    private func signInToMicrosoft(again accountID: String?) async throws -> String {
        try await load()
        let tokens: MicrosoftSignIn.Tokens, address: String
        do {
            tokens = try await microsoft.signIn(hint: accounts.first { $0.source.id == accountID }?.saved.name)
            address = try await self.address(of: tokens)
        } catch let error as URLError where error.code != .cancelled {
            throw error.isOffline ? CalendarSignInFailure.offline : .failed(L("O login da Microsoft não respondeu.", "Microsoft's sign-in did not answer."))
        }
        // The same account again gets the new tokens, whichever button led here.
        if let known = accounts.first(where: { $0.saved.name.lowercased() == address.lowercased() }) {
            try await known.source.use(tokens)
            broadcaster.send(())
            return known.source.id
        }
        try Task.checkCancellation()
        let saved = SavedCalendarAccount(route: .outlook, name: address), source = source(saved)
        do {
            try await source.use(tokens)
            try await repository.save(saved)
        } catch {
            try? secrets.setSecret(nil, for: MicrosoftCalendar.secretKey(saved.id))
            throw error
        }
        accounts.append((saved, source))
        broadcaster.send(())
        return source.id
    }

    /// https://learn.microsoft.com/graph/api/user-get
    private func address(of tokens: MicrosoftSignIn.Tokens) async throws -> String {
        guard let url = URL(string: "\(MicrosoftSignIn.graph)/v1.0/me?$select=mail,userPrincipalName") else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(tokens.access)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await microsoft.send(request)
        let me = try? JSONValue(parsing: String(decoding: data, as: UTF8.self))
        guard response.statusCode == 200, let address = me?.text("mail") ?? me?.text("userPrincipalName") else {
            throw CalendarSignInFailure.failed(L("A Microsoft não disse de quem é a conta. Tente de novo.", "Microsoft did not say whose account it is. Try again."))
        }
        return address
    }

    private func signInToGoogle(again id: UUID?) async throws -> String {
        let known = await connections.currentStates().first { $0.id == id }
        let entry = ConnectionCatalog.googleCalendar
        guard case .oauthClient(_, let scopes) = entry.auth else { throw ConnectionError.missingClientID }
        let config = known?.config ?? ConnectionConfig(
            name: entry.name, catalogID: entry.id, transport: entry.transport, auth: .oauthClient(clientID: registration.google, scopes: scopes)
        )
        let states = connections.states()
        do {
            if known == nil {
                try await connections.save(config, secret: registration.googleSecret)
            } else {
                await connections.connect(id: config.id)
            }
            var isListed = false
            for await all in states {
                let status = all.first { $0.id == config.id }?.status
                // The account was connected already, and that connection took the new sign-in.
                if status == nil, isListed, let twin = all.first(where: { $0.wasThereAlready && $0.config.catalogID == entry.id }) {
                    return twin.id.uuidString
                }
                switch status {
                case .connected: return config.id.uuidString
                case .failed(let message): throw CalendarSignInFailure.failed(message)
                // Removed meanwhile, on another screen.
                case nil where isListed: throw CancellationError()
                case nil, .disconnected, .connecting, .authorizing: isListed = status != nil
                }
            }
            throw CancellationError()
        } catch {
            // One that never worked is not worth keeping. On its own, since whoever asked may be gone.
            if known == nil { await Task { [connections] in try? await connections.remove(id: config.id) }.value }
            throw error
        }
    }

    public func check(calendar address: String, of accountID: String) async throws {
        guard let source = await google.sources().first(where: { $0.id == accountID }) as? GoogleCalendar else { throw CalendarFailure.accountGone }
        try await source.check(address)
    }

    // MARK: Leaving

    public func remove(_ accountID: String) async throws {
        guard let id = UUID(uuidString: accountID) else { return }
        try await load()
        guard let index = accounts.firstIndex(where: { $0.saved.id == id }) else { return try await connections.remove(id: id) }
        try await forget(accounts[index].saved.id)
    }

    public func removeAll() async throws {
        try await load()
        var failure: (any Error)?
        for account in accounts {
            do { try await forget(account.saved.id) } catch { failure = error }
        }
        if let failure { throw failure }
    }

    /// The secret goes first: while it resists, the account stays listed and can be removed again.
    private func forget(_ id: UUID) async throws {
        guard let account = accounts.first(where: { $0.saved.id == id }) else { return }
        await account.source.close()
        do {
            try secrets.setSecret(nil, for: MicrosoftCalendar.secretKey(id))
            try await repository.delete(id: id)
        } catch {
            // It works again with what is still there.
            if let index = accounts.firstIndex(where: { $0.saved.id == id }) { accounts[index].source = source(account.saved) }
            throw error
        }
        accounts.removeAll { $0.saved.id == id }
        broadcaster.send(())
    }
}

/// The requests of the calendars that are not connections.
enum Web {
    static let send: WebSend = { request in
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, response)
    }

    /// Nothing of an account stays on disk, and no request waits for long.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration, delegate: StayHere(), delegateQueue: nil)
    }()

    /// A token never follows a redirect to another address: neither of the two services sends one.
    private final class StayHere: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) { completionHandler(nil) }
    }
}
