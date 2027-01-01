import Foundation
import MCP
import NocthlyCore

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(System)
import System
#else
@preconcurrency import SystemPackage
#endif

/// What one attempt to reach a server needs. Holds secrets: it is never logged, stored or shown.
struct LinkRequest: Sendable {
    var config: ConnectionConfig
    var secret: String?
    /// The values for a program's environment, which the config only names.
    var environment: [String: String]
    var tokens: any OAuthTokenStorage
    /// The person is waiting: a sign-in page and questions are welcome.
    var isInteractive: Bool
    /// Sign in before connecting, for servers that only object when a tool is called.
    var signsInFirst: Bool
    /// What a tool turned out to need beyond the saved sign-in. The person is asked for it before connecting.
    var missingScopes: Set<String> = []
    var openURL: @Sendable (URL) async -> Void
    /// Hears when the browser opens and when it answers.
    var onWaiting: @Sendable (Bool) async -> Void
    /// Hears what a refused call would need.
    var onMissingScopes: @Sendable (Set<String>) async -> Void = { _ in }
    /// The fingerprint to accept from a server at `https://127.0.0.1`.
    var confirmedCertificate: @Sendable (URL) async throws -> String
}

/// A way to a server, before anything was said over it.
struct ServerLink: Sendable {
    var transport: any Transport
    var isLocalProgram = false
    /// Runs before the first message.
    var prepare: @Sendable () async throws -> Void = {}
    /// Runs once the server answered. From here on nothing may open the browser.
    var settle: @Sendable () -> Void = {}
    /// Runs after the transport is disconnected.
    var close: @Sendable () async -> Void = {}
    /// Turns a failure into a better one, when the link knows more.
    var explain: @Sendable (any Error) async -> any Error = { $0 }
    /// Reads a page of the service with the sign-in of the connection. `nil` when it has none.
    var read: (@Sendable (URL) async throws -> Data)?
}

/// The token goes to the page that was asked for and to nobody else.
final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) { completionHandler(nil) }
}

struct LinkOpener: Sendable {
    var open: @Sendable (LinkRequest) async throws -> ServerLink

    /// `protocolClasses` lets tests answer the requests.
    static func live(
        shell: ShellEnvironment = .shared, protocolClasses: @escaping @Sendable () -> [AnyClass] = { [] }
    ) -> LinkOpener {
        LinkOpener { request in
            switch request.config.transport {
            case .stdio(let command, let arguments, _):
                try await program(command, arguments: arguments, request: request, shell: shell)
            case .http where FigmaServer.isFor(request.config):
                try figma(request, protocolClasses: protocolClasses)
            case .http(let url):
                try await http(url, request: request, protocolClasses: protocolClasses)
            }
        }
    }

    private static func figma(_ request: LinkRequest, protocolClasses: @escaping @Sendable () -> [AnyClass]) throws -> ServerLink {
        guard let key = request.secret.map({ HeaderSecret($0).key }), !key.isEmpty else { throw ConnectionError.missingSecret }
        return FigmaServer(token: key) { sessionConfiguration(protocolClasses()) }.link()
    }

    // MARK: HTTP

    private static func http(
        _ url: URL, request: LinkRequest, protocolClasses: @escaping @Sendable () -> [AnyClass]
    ) async throws -> ServerLink {
        var headers: [String: String] = [:]
        let secret = request.secret.map { HeaderSecret($0) }
        #if canImport(Security)
        headers[GuardedRequestProtocol.mark] = "1"
        if LocalCertificate.isEligible(url) {
            headers[GuardedRequestProtocol.certificateMark] = try await request.confirmedCertificate(url)
        }
        if case .header(let name, _) = request.config.auth,
            ([name] + (secret?.headers.map(\.name) ?? [])).contains(where: ConnectionRules.followsRedirects) {
            headers[GuardedRequestProtocol.keyMark] = "1"
        }
        #endif
        let configuration = { @Sendable in sessionConfiguration(protocolClasses()) }
        if case .header(let name, let prefix) = request.config.auth {
            guard let secret, !secret.key.isEmpty else { throw ConnectionError.missingSecret }
            // The key is not replaced by another spelling of its header, nor what was marked above.
            var taken = Set((headers.keys + [name]).map { $0.lowercased() })
            for header in secret.headers where taken.insert(header.name.lowercased()).inserted { headers[header.name] = header.value }
            headers[name] = headerValue(prefix: prefix, secret: secret.key)
        }
        for (name, value) in ConnectionCatalog.headers(for: request.config) where !headers.keys.contains(where: { $0.lowercased() == name.lowercased() }) {
            headers[name] = value
        }

        let signIn = try signIn(for: request)
        let transport = HTTPClientTransport(
            endpoint: url, configuration: configuration(), authorizer: signIn?.authorizer,
            requestModifier: headers.isEmpty ? nil : { @Sendable [headers] request in
                for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
            }
        )
        guard let (browser, authorizer) = signIn else { return ServerLink(transport: transport) }
        return ServerLink(
            transport: transport,
            prepare: {
                guard request.signsInFirst || !request.missingScopes.isEmpty else { return }
                let hasToken = try await !authorizer.authorizationHeaders(for: url, method: "POST").isEmpty
                let challenge: HTTPAuthorizationChallenge
                if hasToken, !request.missingScopes.isEmpty {
                    // The saved token still works, so only what the server said about the call makes the SDK ask again. It
                    // adds the scopes the token already has.
                    let scopes = request.missingScopes.sorted().joined(separator: " ")
                    challenge = HTTPAuthorizationChallenge(
                        statusCode: 403, headers: ["WWW-Authenticate": "Bearer error=\"insufficient_scope\", scope=\"\(scopes)\""], endpoint: url
                    )
                } else if !hasToken {
                    challenge = HTTPAuthorizationChallenge(statusCode: 401, headers: [:], endpoint: url)
                } else {
                    return
                }
                let session = URLSession(configuration: configuration())
                defer { session.finishTasksAndInvalidate() }
                _ = try await authorizer.handleChallenge(challenge, session: session)
            },
            settle: { browser.finish() },
            close: { browser.finish() },
            read: { page in
                var request = URLRequest(url: page, timeoutInterval: 15)
                for (name, value) in try await authorizer.authorizationHeaders(for: url, method: "GET") {
                    request.setValue(value, forHTTPHeaderField: name)
                }
                let session = URLSession(configuration: configuration(), delegate: NoRedirects(), delegateQueue: nil)
                defer { session.finishTasksAndInvalidate() }
                let (data, response) = try await session.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 100_000 else { throw URLError(.badServerResponse) }
                return data
            }
        )
    }

    private static func signIn(for request: LinkRequest) throws -> (browser: BrowserSignIn, authorizer: OAuthAuthorizer)? {
        let authentication: OAuthConfiguration.TokenEndpointAuthentication
        var scopes: [String] = []
        switch request.config.auth {
        case .none, .header:
            return nil
        case .oauth:
            authentication = .dynamicRegistration
        case .oauthClient(let clientID, let requested):
            guard !clientID.isEmpty else { throw ConnectionError.missingClientID }
            scopes = requested
            authentication = request.secret.map { .clientSecretPost(clientID: clientID, clientSecret: $0) }
                ?? .publicClient(clientID: clientID)
        }
        let browser = try BrowserSignIn(
            isInteractive: request.isInteractive, account: request.config.account, openURL: request.openURL,
            onWaiting: request.onWaiting, onMissingScopes: request.onMissingScopes
        )
        if !scopes.isEmpty { scopes += request.missingScopes.subtracting(scopes).sorted() }
        return (browser, browser.authorizer(auth: authentication, scopes: scopes, storage: request.tokens))
    }

    /// `Bearer` and `abc` make `Bearer abc`, whether or not the prefix came with its space.
    static func headerValue(prefix: String, secret: String) -> String {
        guard let last = prefix.last, last.isLetter || last.isNumber else { return prefix + secret }
        return prefix + " " + secret
    }

    private static func sessionConfiguration(_ protocolClasses: [AnyClass]) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpMaximumConnectionsPerHost = HTTPClientTransport.defaultMaximumConnectionsPerHost
        // The client has its own deadline for every request. This one would only cut idle event streams, and
        // each cut costs a new request.
        configuration.timeoutIntervalForRequest = 3600
        configuration.httpShouldSetCookies = false
        var classes = protocolClasses
        #if canImport(Security)
        // Only for what has one of its marks.
        classes.append(GuardedRequestProtocol.self)
        #endif
        if !classes.isEmpty { configuration.protocolClasses = classes + (configuration.protocolClasses ?? []) }
        return configuration
    }

    // MARK: Local program

    private static func program(
        _ command: String, arguments: [String], request: LinkRequest, shell: ShellEnvironment
    ) async throws -> ServerLink {
        let variables = await shell.variables(adding: request.environment)
        guard let executable = ShellEnvironment.executable(command, path: variables["PATH"] ?? "") else {
            throw ConnectionError.commandNotFound(command)
        }
        try Task.checkCancellation()
        let child: ChildProcess
        do {
            child = try ChildProcess(
                executable: executable, arguments: arguments, environment: variables,
                secrets: Array(request.environment.values)
            )
        } catch {
            throw ConnectionError.launchFailed(command)
        }
        let transport = StdioTransport(
            input: FileDescriptor(rawValue: child.output.fileHandleForReading.fileDescriptor),
            output: FileDescriptor(rawValue: child.inputDescriptor)
        )
        return ServerLink(
            transport: transport, isLocalProgram: true,
            close: {
                await child.stop()
                try? child.output.fileHandleForReading.close()
            },
            explain: { error in
                // The pipe closes a moment before the exit is known.
                guard await child.waitForExit(atMost: .milliseconds(200)) else { return error }
                return ConnectionError.processFailed(child.lastError)
            }
        )
    }
}
