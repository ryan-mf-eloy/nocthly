import Foundation

/// An address as a person reads it: the site, whose mark it gets, and where it leads.
nonisolated struct ClipLink: Hashable, Sendable {
    /// `nil` when it is not an address after all.
    var url: URL?
    /// "github.com", without "www.".
    var host: String
    /// The site without its domain, "github", which gives a site without a mark its initial.
    var site: String
    /// A catalog id of `ServiceIcon`, only for addresses that really belong to the service.
    var service: String?
    /// What comes after the host, readable. Empty for the front page.
    var path: String

    init(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = URLComponents(string: text) ?? URLComponents(string: "https://\(text)")
        let full = parts?.host?.lowercased() ?? ""
        url = parts?.url
        host = full.hasPrefix("www.") ? String(full.dropFirst(4)) : full
        path = Self.readable(parts?.path ?? "")
        site = Self.site(of: host)
        service = Self.service(host: host, path: parts?.path ?? "")
        if host.isEmpty {
            // "mailto:", "slack:" and others have no host, and then all of it is the address.
            host = parts?.scheme.map { "\($0):" } ?? text
            site = parts?.scheme ?? text
            if path.isEmpty { path = text }
        }
    }

    /// Only pages of the web are opened from here. An address of another kind may start something in an app.
    var isWeb: Bool { ["http", "https"].contains(url?.scheme?.lowercased() ?? "") }

    private static func readable(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return trimmed.removingPercentEncoding ?? trimmed
    }

    /// "exemplo" for "loja.exemplo.com.br".
    private static func site(of host: String) -> String {
        var labels = host.split(separator: ".").map(String.init)
        guard labels.count > 1, labels.last?.allSatisfy(\.isNumber) != true else { return host }
        let country = labels.removeLast()
        if country.count == 2, labels.count > 1, let last = labels.last, ["com", "co", "org", "net", "gov", "edu", "ac", "ne", "or"].contains(last) {
            labels.removeLast()
        }
        return labels.last ?? host
    }

    /// A name somewhere in an address proves nothing ("notion.example.com"), so the domain itself has to match.
    private static func service(host: String, path: String) -> String? {
        for (domain, id) in domains where host == domain || host.hasSuffix("." + domain) {
            switch id {
            case "google-docs" where path.hasPrefix("/spreadsheets"): return "google-sheets"
            case "google-docs" where path.hasPrefix("/presentation"): return "google-drive"
            case "jira" where path.hasPrefix("/wiki"): return "confluence"
            default: return id
            }
        }
        return nil
    }

    private static let domains: [(String, String)] = [
        ("docs.google.com", "google-docs"), ("sheets.google.com", "google-sheets"), ("drive.google.com", "google-drive"),
        ("mail.google.com", "gmail"), ("calendar.google.com", "google-calendar"), ("meet.google.com", "google-meet"),
        ("gemini.google.com", "gemini"), ("antigravity.google", "antigravity"), ("github.com", "github"), ("gitlab.com", "gitlab"),
        ("notion.so", "notion"), ("notion.com", "notion"), ("notion.site", "notion"), ("linear.app", "linear"), ("figma.com", "figma"),
        ("slack.com", "slack"), ("zoom.us", "zoom"), ("zoom.com", "zoom"), ("teams.microsoft.com", "teams"), ("teams.live.com", "teams"),
        ("onedrive.live.com", "onedrive"), ("dropbox.com", "dropbox"), ("box.com", "box"), ("icloud.com", "icloud"), ("apple.com", "apple"),
        ("atlassian.net", "jira"), ("atlassian.com", "atlassian"), ("asana.com", "asana"), ("airtable.com", "airtable"),
        ("clickup.com", "clickup"), ("canva.com", "canva"), ("cloudflare.com", "cloudflare"), ("discord.com", "discord"),
        ("discord.gg", "discord"), ("huggingface.co", "huggingface"), ("hubspot.com", "hubspot"), ("intercom.com", "intercom"),
        ("openai.com", "openai"), ("chatgpt.com", "openai"), ("claude.ai", "claude"), ("claude.com", "claude"), ("anthropic.com", "claude"),
        ("sentry.io", "sentry"), ("posthog.com", "posthog"), ("superhuman.com", "superhuman"), ("vidiq.com", "vidiq"), ("stripe.com", "stripe"), ("supabase.com", "supabase"), ("todoist.com", "todoist"), ("vercel.com", "vercel"),
        ("zapier.com", "zapier"), ("spotify.com", "spotify"), ("obsidian.md", "obsidian"), ("granola.ai", "granola"),
        ("higgsfield.ai", "higgsfield"), ("postgresql.org", "postgres"), ("modelcontextprotocol.io", "mcp"),
    ]
}
