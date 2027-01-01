import Foundation
import NocthlyCore

/// How each service says whose account a connection is of: only what it documents for that, with the permissions the
/// connection already has. A service that is not here is known by the name the person gives.
struct AccountLookup: Sendable {
    enum Way: Sendable {
        /// A page of the same company, which takes the token of the connection.
        case page(URL)
        /// A tool of the server that only reads and costs nothing.
        case tool(String, JSONValue = [:])
    }

    var way: Way
    /// Where the answer names the person, by the first of these that is there.
    var person: [String]
    /// And where it names their workspace, for services in which one person can have several.
    var place: [String] = []
    /// Whether two connections of one account are the same connection. Not where one person can give each of them
    /// different places, such as the repositories of a GitHub token or the sites of Atlassian.
    var isWhole = true

    static func of(_ config: ConnectionConfig) -> AccountLookup? {
        // Nobody else gets the token, or is believed about whose it is.
        guard ConnectionCatalog.isTrusted(config), let id = config.catalogID else { return nil }
        return known[id]
    }

    private static let known: [String: AccountLookup] = {
        var known: [String: AccountLookup] = [
            "notion": AccountLookup(way: .tool("notion-get-self"), person: ["user.email", "user.name"], place: ["workspace.name"]),
            "granola": AccountLookup(way: .tool("get_account_info"), person: ["email"]),
            "todoist": AccountLookup(way: .tool("user-info"), person: ["email", "fullName"]),
            "github": AccountLookup(way: .tool("get_me"), person: ["login"], isWhole: false),
            "atlassian": AccountLookup(way: .tool("atlassianUserInfo"), person: ["email", "emailAddress", "name", "displayName"], isWhole: false),
            "sentry": AccountLookup(way: .tool("whoami"), person: ["user.email", "email", "user.name"], isWhole: false),
            "clickup": AccountLookup(way: .tool("clickup_get_user"), person: ["email", "user.email", "username", "user.username"], isWhole: false),
            "stripe": AccountLookup(way: .tool("get_stripe_account_info"), person: ["display_name", "email", "account_id", "id"], isWhole: false),
            "figma": AccountLookup(way: .tool("whoami"), person: ["email", "handle"]),
            // The token is only for the MCP server, so the user page of the API is closed to it.
            "gitlab": AccountLookup(way: .tool("get_user", ["me": true]), person: ["username"]),
            "vidiq": AccountLookup(way: .tool("vidiq_user_channels"), person: ["authenticatedAs"]),
        ]
        func page(_ id: String, _ address: String, person: [String], place: [String] = [], isWhole: Bool = true) {
            known[id] = URL(string: address).map { AccountLookup(way: .page($0), person: person, place: place, isWhole: isWhole) }
        }
        page("gmail", "https://gmail.googleapis.com/gmail/v1/users/me/profile", person: ["emailAddress"])
        // The main calendar has the address of the account for its id.
        page("google-calendar", "https://www.googleapis.com/calendar/v3/users/me/calendarList/primary", person: ["id"])
        page("google-drive", "https://www.googleapis.com/drive/v3/about?fields=user(emailAddress)", person: ["user.emailAddress"])
        page("slack", "https://slack.com/api/auth.test", person: ["user"], place: ["team"])
        page("superhuman", "https://mcp.auth.mail.superhuman.com/oauth2/userinfo", person: ["email"])
        // Each sign-in can be for other projects.
        page("posthog", "https://oauth.posthog.com/oauth/userinfo/", person: ["email", "name"], isWhole: false)
        return known
    }()

    /// The account in an answer. `nil` when it does not say.
    func account(in text: String) -> String? {
        guard let answer = try? JSONValue(parsing: Data(text.utf8)) else { return Self.address(in: text) }
        let found = [person, place].compactMap { paths in paths.lazy.compactMap { Self.value(at: $0, in: answer) }.first }
        // A workspace alone could be anybody's.
        guard !found.isEmpty, person.contains(where: { Self.value(at: $0, in: answer) != nil }) else { return Self.address(in: text) }
        return found.joined(separator: " · ")
    }

    private static func value(at path: String, in answer: JSONValue) -> String? {
        let value = path.split(separator: ".").reduce(answer) { value, key in value.find(String(key)) ?? .null }
        return value.isScalar ? value.displayText.flatMap(clean) : nil
    }

    private static func address(in text: String) -> String? {
        text.prefix(4000).firstMatch(of: /[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+/).flatMap { clean(String($0.0)) }
    }

    /// It comes from outside and is shown beside names the person trusts, and told to models: one short line of letters.
    static func clean(_ text: String) -> String? {
        let kept = text.unicodeScalars.map { scalar -> Character in
            switch scalar.properties.generalCategory {
            case .control, .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator: " "
            default: Character(scalar)
            }
        }
        let line = String(kept).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !line.isEmpty else { return nil }
        return line.count > 80 ? String(line.prefix(80)) + "…" : line
    }
}
