import Foundation
import MCP
import NocthlyCore

/// The browser side of one connection attempt. Allowed to open the browser only while the person waits for it:
/// a token that expires in the background must not pop up a page.
final class BrowserSignIn: OAuthAuthorizationDelegate {
    static let timeout: Duration = .seconds(300)

    private let listener: LoopbackListener?
    private let canPresent: MutexBox<Bool>
    /// The server that is about to be asked.
    private let issuer = MutexBox<String?>(nil)
    private let openURL: @Sendable (URL) async -> Void
    private let onWaiting: @Sendable (Bool) async -> Void
    private let onMissingScopes: @Sendable (Set<String>) async -> Void

    /// `onWaiting` hears when the browser opens and when the answer arrives. `onMissingScopes` hears what a server wants
    /// beyond what the person agreed to, when nobody is there to be asked.
    init(
        isInteractive: Bool, openURL: @escaping @Sendable (URL) async -> Void,
        onWaiting: @escaping @Sendable (Bool) async -> Void,
        onMissingScopes: @escaping @Sendable (Set<String>) async -> Void = { _ in }
    ) throws {
        listener = isInteractive ? try LoopbackListener() : nil
        canPresent = MutexBox(isInteractive)
        self.openURL = openURL
        self.onWaiting = onWaiting
        self.onMissingScopes = onMissingScopes
    }

    var redirectURI: URL {
        listener?.redirectURI ?? URL(string: "http://127.0.0.1\(LoopbackListener.path)") ?? URL(fileURLWithPath: "/")
    }

    /// Ends the attempt: the port closes, and later needs for a sign-in fail with `signInRequired`.
    func finish() {
        canPresent.withLock { $0 = false }
        listener?.close()
    }

    func authorizer(auth: OAuthConfiguration.TokenEndpointAuthentication, scopes: [String], storage: any OAuthTokenStorage)
        -> OAuthAuthorizer
    {
        var configuration = OAuthConfiguration.authorizationCode(
            authentication: auth, redirectURI: redirectURI, delegate: self
        )
        configuration.clientName = "Nocthly"
        configuration.applicationType = .native
        // Runs before the client is registered or the browser opens. Returning nil goes on with the code flow.
        configuration.accessTokenProvider = { [canPresent, issuer, onMissingScopes] context, _ in
            guard !canPresent.withLock({ $0 }) else {
                issuer.withLock { $0 = context.authorizationServer?.absoluteString }
                return nil
            }
            if context.statusCode == 403 {
                await onMissingScopes((context.challengedScopes ?? []).union(context.requestedScopes ?? []))
            }
            throw ConnectionError.signInRequired
        }
        return OAuthAuthorizer(
            configuration: configuration, tokenStorage: storage,
            scopeSelector: scopes.isEmpty ? DefaultOAuthScopeSelector() : FixedScopes(scopes: Set(scopes))
        )
    }

    func presentAuthorizationURL(_ url: URL, redirectURI: URL) async throws -> URL {
        guard let listener, canPresent.withLock({ $0 }),
            let state = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "state" })?.value
        else { throw ConnectionError.signInRequired }
        let page = Self.adjusted(url)
        guard ["https", "http"].contains(page.scheme?.lowercased()) else { throw ConnectionError.invalidAddress }

        listener.expect(state: state, issuer: issuer.withLock { $0 })
        await onWaiting(true)
        await openURL(page)
        let outcome: LoopbackListener.Outcome
        do {
            outcome = try await Client.withTimeout(Self.timeout) { try await listener.waitForRedirect() }
        } catch is RequestTimeoutError {
            await onWaiting(false)
            throw ConnectionError.signInTimedOut
        } catch {
            await onWaiting(false)
            throw error
        }
        await onWaiting(false)
        switch outcome {
        case .redirect(let url): return url
        case .refused(let reason): throw ConnectionError.signInRefused(reason)
        }
    }

    /// Google only issues a refresh token when asked with its own parameters.
    static func adjusted(_ url: URL) -> URL {
        guard url.host?.lowercased() == "accounts.google.com",
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return url }
        let present = Set(components.queryItems?.map(\.name) ?? [])
        let extra = [("access_type", "offline"), ("prompt", "consent")].filter { !present.contains($0.0) }
        // The encoded form keeps what the SDK escaped, such as "+".
        components.percentEncodedQueryItems = (components.percentEncodedQueryItems ?? [])
            + extra.map { URLQueryItem(name: $0.0, value: $0.1) }
        return components.url ?? url
    }
}

/// Asks for what the connection was set up with, not for everything the server supports.
struct FixedScopes: OAuthScopeSelecting {
    let scopes: Set<String>
    private let standard = DefaultOAuthScopeSelector()

    init(scopes: Set<String>) { self.scopes = scopes }

    func selectScopes(challengeScopes: Set<String>?, scopesSupported: [String]?) -> Set<String>? { scopes }
    func parseScopeString(_ scope: String) -> Set<String> { standard.parseScopeString(scope) }
    func serialize(_ scopes: Set<String>) -> String? { standard.serialize(scopes) }
}
