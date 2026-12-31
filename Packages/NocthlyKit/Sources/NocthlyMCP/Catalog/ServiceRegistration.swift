import Foundation
import NocthlyCore

/// What this copy of the app is called at services that do not register apps by themselves. Whoever builds the app fills it
/// in, and signing in there is one click. docs/GITHUB.md says how.
public struct ServiceRegistration: Sendable {
    public var gitHub: String
    /// GitHub asks for it even from an app that cannot keep it. By itself it opens nobody's account.
    public var gitHubSecret: String

    public init(gitHub: String = "", gitHubSecret: String = "") {
        self.gitHub = gitHub
        self.gitHubSecret = gitHubSecret
    }

    /// From the `Info.plist` of the app.
    public init(info: [String: Any]) {
        self.init(gitHub: Self.value("NocthlyGitHubClientID", in: info), gitHubSecret: Self.value("NocthlyGitHubClientSecret", in: info))
    }

    var hasGitHub: Bool { !gitHub.isEmpty && !gitHubSecret.isEmpty }

    /// The secret a connection signs in with when it uses the app of this copy.
    func secret(for config: ConnectionConfig) -> String? {
        guard hasGitHub, config.catalogID == ConnectionCatalog.github.id, ConnectionCatalog.isTrusted(config),
            case .oauthClient(gitHub, _) = config.auth
        else { return nil }
        return gitHubSecret
    }

    static func value(_ key: String, in info: [String: Any]) -> String {
        let text = (info[key] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // A setting that nobody defined stays as it was written.
        return text.contains("$(") || text.contains("${") ? "" : text
    }
}
