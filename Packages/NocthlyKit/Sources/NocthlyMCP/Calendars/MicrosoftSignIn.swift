import Foundation
import NocthlyCore

#if canImport(CryptoKit)
import CryptoKit
#else
// Comes along with the MCP SDK, which uses it for the same thing.
import Crypto
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// One request of a calendar. Injected, so that no test leaves this Mac.
typealias WebSend = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

/// Signs in to a Microsoft account as an app without a secret of its own: authorization code with PKCE, in the browser.
/// https://learn.microsoft.com/entra/identity-platform/v2-oauth2-auth-code-flow
struct MicrosoftSignIn: Sendable {
    struct Tokens: Codable, Hashable, Sendable {
        var access: String
        var refresh: String?
        var expires: Date

        /// One that ends while the request travels is of no use.
        func isGood(at date: Date) -> Bool { expires.timeIntervalSince(date) > 60 }
    }

    /// The account of now is not good any more, and only the person can change that.
    struct Expired: LocalizedError {
        var errorDescription: String? { ConnectionError.signInRequired.errorDescription }
    }

    static let graph = "https://graph.microsoft.com"
    /// The least that shows an agenda and answers an invitation. The first keeps the person signed in, the second says who it is.
    static let scopes = ["offline_access", "\(graph)/User.Read", "\(graph)/Calendars.ReadWrite"]
    static let timeout: Duration = .seconds(600)

    let clientID: String
    let send: WebSend
    let openURL: @Sendable (URL) async -> Void
    var now: @Sendable () -> Date = { .now }

    // MARK: Signing in

    func signIn(hint: String?) async throws -> Tokens {
        // Of the addresses of this Mac, Microsoft takes any port only of this one.
        let listener = try LoopbackListener(host: "localhost", path: "")
        defer { listener.close() }
        let state = Self.random(), verifier = Self.random(), redirect = listener.redirectURI
        guard let page = page(redirect: redirect, state: state, challenge: Self.challenge(of: verifier), hint: hint) else {
            throw CalendarSignInFailure.failed(ConnectionError.missingClientID.localizedDescription)
        }
        listener.expect(state: state)
        await openURL(page)
        let outcome = try await withThrowingTaskGroup(of: LoopbackListener.Outcome.self) { group in
            group.addTask { try await listener.waitForRedirect() }
            group.addTask {
                try await Task.sleep(for: Self.timeout)
                throw CalendarSignInFailure.timedOut
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw CancellationError() }
            return first
        }
        let answer = listener.answer.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        func value(_ name: String) -> String? { answer.first { $0.name == name }?.value }
        guard case .redirect = outcome, let code = value("code") else {
            throw Self.failure(value("error"), value("error_description"))
        }
        return try await tokens(["grant_type": "authorization_code", "code": code, "redirect_uri": redirect.absoluteString, "code_verifier": verifier])
    }

    func page(redirect: URL, state: String, challenge: String, hint: String?) -> URL? {
        guard !clientID.isEmpty else { return nil }
        return Self.address("common/oauth2/v2.0/authorize", [
            ("client_id", clientID), ("response_type", "code"), ("redirect_uri", redirect.absoluteString), ("response_mode", "query"),
            ("scope", Self.scopes.joined(separator: " ")), ("state", state), ("code_challenge", challenge), ("code_challenge_method", "S256"),
            // Whoever adds a second account is signed in with the first one.
            ("prompt", "select_account"),
        ] + (hint.map { [("login_hint", $0)] } ?? []))
    }

    /// Where the administrator of a company lets everybody in it use the app.
    /// https://learn.microsoft.com/entra/identity-platform/v2-admin-consent
    var approvalPage: URL? {
        guard !clientID.isEmpty else { return nil }
        return Self.address("organizations/v2.0/adminconsent", [
            ("client_id", clientID), ("scope", Self.scopes.dropFirst().joined(separator: " ")), ("redirect_uri", "http://localhost"),
            ("state", "nocthly"),
        ])
    }

    // MARK: Tokens

    func renewed(_ tokens: Tokens) async throws -> Tokens {
        guard let refresh = tokens.refresh else { throw Expired() }
        var new = try await self.tokens(["grant_type": "refresh_token", "refresh_token": refresh])
        // The old one goes on when no other comes.
        new.refresh = new.refresh ?? refresh
        return new
    }

    private func tokens(_ fields: [String: String]) async throws -> Tokens {
        guard let url = Self.address("common/oauth2/v2.0/token", []) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let all = fields.merging(["client_id": clientID, "scope": Self.scopes.joined(separator: " ")]) { first, _ in first }
        request.httpBody = Data(Self.form(all.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }).utf8)
        let (data, response) = try await send(request)
        let json = try? JSONValue(parsing: String(decoding: data, as: UTF8.self))
        guard response.statusCode == 200, let access = json?["access_token"]?.stringValue else {
            guard response.statusCode < 500, response.statusCode != 429, let error = json?["error"]?.stringValue, error != "temporarily_unavailable" else {
                throw CalendarSignInFailure.failed(L("O login da Microsoft não respondeu. Tente daqui a pouco.",
                                                     "Microsoft's sign-in did not answer. Try again shortly."))
            }
            if fields["refresh_token"] != nil { throw Expired() }
            throw Self.failure(error, json?["error_description"]?.stringValue)
        }
        let seconds = json?["expires_in"]?.doubleValue ?? json?["expires_in"]?.stringValue.flatMap(Double.init) ?? 3600
        return Tokens(access: access, refresh: json?["refresh_token"]?.stringValue, expires: now().addingTimeInterval(seconds))
    }

    // MARK: What went wrong

    /// Microsoft says why with a number: https://learn.microsoft.com/entra/identity-platform/reference-error-codes
    static func failure(_ error: String?, _ description: String?) -> CalendarSignInFailure {
        let code = description?.firstMatch(of: /AADSTS(\d+)/).flatMap { Int($0.1) }
        return switch code {
        case 65001, 650056, 90094, 90095: .needsAdministrator
        case 65004: .refused
        case 50020, 50105, 50158, 53000, 53001, 53003, 530032, 530035, 650052:
            .failed(L("As regras da sua empresa não deixam usar esta conta aqui.", "The rules of your company do not let this account be used here."))
        case 50011, 50194, 65005, 650057, 650059, 700016, 7000218:
            .failed(L("Esta cópia do Nocthly não está registrada direito na Microsoft. Erro \(code ?? 0).",
                      "This copy of Nocthly is not registered with Microsoft the right way. Error \(code ?? 0)."))
        default:
            switch error {
            case "access_denied": .refused
            case "consent_required": .needsAdministrator
            default:
                .failed(code.map { L("A Microsoft recusou o login. Erro \($0).", "Microsoft refused the sign-in. Error \($0).") }
                    ?? L("A Microsoft recusou o login.", "Microsoft refused the sign-in."))
            }
        }
    }

    // MARK: Pieces

    private static func address(_ path: String, _ fields: [(String, String)]) -> URL? {
        URL(string: "https://login.microsoftonline.com/\(path)" + (fields.isEmpty ? "" : "?" + form(fields)))
    }

    static func form(_ fields: [(String, String)]) -> String {
        fields.map { "\(escaped($0.0))=\(escaped($0.1))" }.joined(separator: "&")
    }

    static func escaped(_ text: String) -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: plain) ?? ""
    }

    static func challenge(of verifier: String) -> String { base64URL(Data(SHA256.hash(data: Data(verifier.utf8)))) }

    /// 256 bits. `SystemRandomNumberGenerator` is meant for this.
    static func random() -> String {
        var generator = SystemRandomNumberGenerator()
        return base64URL(Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
