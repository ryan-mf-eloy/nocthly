import Foundation

/// The environment a command-line app gets: what it needs to find its own login and reach the network, and
/// nothing else. It is an allow-list, so an API key exported in the user's shell never reaches the app and the
/// user's own login is what gets used.
enum CLIEnvironment {
    /// Read from the login shell, because an app opened from the Dock does not see the user's exports.
    static let shellVariables = [
        "PATH", "LANG", "LC_ALL", "LC_CTYPE",
        "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY", "http_proxy", "https_proxy", "all_proxy", "no_proxy",
        "SSL_CERT_FILE", "SSL_CERT_DIR", "NODE_EXTRA_CA_CERTS",
        "CLAUDE_CONFIG_DIR", "CODEX_HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME",
    ]
    static let identityVariables = ["HOME", "USER", "LOGNAME", "SHELL", "TMPDIR"]

    static func filtered(_ environment: [String: String]) -> [String: String] {
        let allowed = Set(shellVariables + identityVariables)
        return environment.filter { allowed.contains($0.key) && !$0.value.isEmpty }
    }

    /// `path` first, then every folder it lacks.
    static func searchPath(_ path: String?, adding folders: [String]) -> String {
        var seen = Set<String>()
        let parts = (path ?? "").split(separator: ":").map(String.init) + folders
        return parts.filter { $0.hasPrefix("/") && seen.insert($0).inserted }.joined(separator: ":")
    }
}
