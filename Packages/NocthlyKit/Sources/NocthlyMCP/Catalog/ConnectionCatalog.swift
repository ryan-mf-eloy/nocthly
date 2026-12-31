import Foundation
import NocthlyCore

/// The services Nocthly offers by name.
public enum ConnectionCatalog {
    public static let entries: [CatalogEntry] = [
        notion, granola, linear, higgsfield, slack, gmail, googleCalendar, googleDrive, github, obsidian,
    ]

    public static func entry(id: String?) -> CatalogEntry? {
        id.flatMap { id in entries.first { $0.id == id } }
    }

    /// The entry a server address belongs to.
    public static func entry(for url: URL) -> CatalogEntry? {
        entries.first { entry in
            guard case .http(let known) = entry.transport else { return false }
            return known.scheme == url.scheme?.lowercased() && known.host == url.host?.lowercased()
                && known.port == url.port && trimmed(known.path) == trimmed(url.path)
        }
    }

    /// Whether the server's own annotations can be believed: only a catalog entry reached at its own address.
    /// The `catalogID` alone proves nothing, since anyone can write it in a file.
    static func isTrusted(_ config: ConnectionConfig) -> Bool {
        guard let known = entry(id: config.catalogID), case .http(let url) = config.transport else { return false }
        return entry(for: url)?.id == known.id
    }

    private static func trimmed(_ path: String) -> String {
        path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}

extension ConnectionCatalog {
    private static func http(_ address: String) -> ConnectionTransport { .http(url: constant(address)) }

    /// Only for the literals below, which the tests load.
    private static func constant(_ address: String) -> URL { URL(string: address)! }

    private static let clientID = CatalogEntry.Input(
        kind: .clientID, label: BilingualText("ID do cliente", "Client ID")
    )
    private static let clientSecret = CatalogEntry.Input(
        kind: .clientSecret, label: BilingualText("Segredo do cliente", "Client secret")
    )

    // MARK: One click

    static let notion = CatalogEntry(
        id: "notion", name: "Notion",
        summary: BilingualText("Páginas, bancos de dados e busca", "Pages, databases and search"),
        transport: http("https://mcp.notion.com/mcp"), auth: .oauth, signIn: .oneClick,
        helpURL: constant("https://developers.notion.com/docs/mcp"), symbol: "doc.text"
    )

    static let granola = CatalogEntry(
        id: "granola", name: "Granola",
        summary: BilingualText("Notas e transcrições das suas reuniões", "Notes and transcripts of your meetings"),
        transport: http("https://mcp.granola.ai/mcp"), auth: .oauth, signIn: .oneClick,
        helpURL: constant("https://docs.granola.ai/help-center/sharing/integrations/mcp"), symbol: "waveform"
    )

    static let linear = CatalogEntry(
        id: "linear", name: "Linear",
        summary: BilingualText("Tarefas, projetos e ciclos", "Issues, projects and cycles"),
        transport: http("https://mcp.linear.app/mcp"), auth: .oauth, signIn: .oneClick,
        helpURL: constant("https://linear.app/docs/mcp"), symbol: "checklist"
    )

    static let higgsfield = CatalogEntry(
        id: "higgsfield", name: "Higgsfield",
        summary: BilingualText("Imagens e vídeos gerados por IA", "AI-generated images and videos"),
        transport: http("https://mcp.higgsfield.ai/mcp"), auth: .oauth, signIn: .oneClick,
        helpURL: constant("https://higgsfield.ai/mcp"), symbol: "wand.and.stars"
    )

    // MARK: The person's own OAuth client

    static let slack = CatalogEntry(
        id: "slack", name: "Slack",
        summary: BilingualText("Canais, conversas e busca", "Channels, conversations and search"),
        transport: http("https://mcp.slack.com/mcp"),
        auth: .oauthClient(clientID: "", scopes: [
            "search:read.public", "search:read.private", "search:read.mpim", "search:read.im", "search:read.files",
            "search:read.users", "channels:history", "groups:history", "mpim:history", "im:history", "channels:read",
            "groups:read", "users:read", "chat:write", "canvases:read",
        ]),
        signIn: .ownClient, inputs: [clientID, clientSecret],
        steps: [
            BilingualText(
                "Crie um app interno em api.slack.com/apps e, em Agents, ligue o servidor MCP.",
                "Create an internal app at api.slack.com/apps and, under Agents, turn on the MCP server."
            ),
            BilingualText(
                "Em OAuth & Permissions, adicione http://127.0.0.1 às Redirect URLs e os escopos de usuário.",
                "Under OAuth & Permissions, add http://127.0.0.1 to the Redirect URLs, and the user scopes."
            ),
            BilingualText(
                "Copie o Client ID e o Client Secret de Basic Information.",
                "Copy the Client ID and Client Secret from Basic Information."
            ),
        ],
        helpURL: constant("https://docs.slack.dev/ai/slack-mcp-server/connect-to-harnesses"), symbol: "number"
    )

    static let gmail = google(
        id: "gmail", name: "Gmail", host: "gmailmcp",
        summary: BilingualText("Leitura, busca e rascunhos de e-mail", "Read, search and draft email"),
        api: "Gmail", scopes: ["https://www.googleapis.com/auth/gmail.modify"], symbol: "envelope"
    )

    static let googleCalendar = google(
        id: "google-calendar", name: "Google Calendar", host: "calendarmcp",
        summary: BilingualText("Eventos e horários livres", "Events and free time"),
        api: "Google Calendar",
        scopes: [
            "https://www.googleapis.com/auth/calendar.events",
            "https://www.googleapis.com/auth/calendar.calendarlist.readonly",
            "https://www.googleapis.com/auth/calendar.freebusy",
        ],
        symbol: "calendar"
    )

    static let googleDrive = google(
        id: "google-drive", name: "Google Drive", host: "drivemcp",
        summary: BilingualText("Arquivos, documentos e busca", "Files, documents and search"),
        api: "Google Drive",
        scopes: ["https://www.googleapis.com/auth/drive.readonly", "https://www.googleapis.com/auth/drive.file"],
        symbol: "folder"
    )

    private static func google(
        id: String, name: String, host: String, summary: BilingualText, api: String, scopes: [String], symbol: String
    ) -> CatalogEntry {
        CatalogEntry(
            id: id, name: name, summary: summary, transport: http("https://\(host).googleapis.com/mcp/v1"),
            auth: .oauthClient(clientID: "", scopes: scopes), signIn: .ownClient, inputs: [clientID, clientSecret],
            steps: [
                BilingualText(
                    "No Google Cloud, crie um projeto e ative a API e o servidor MCP: \(api).",
                    "In Google Cloud, create a project and enable the API and the MCP server: \(api)."
                ),
                BilingualText(
                    "Na tela de consentimento, ponha seu e-mail como usuário de teste. Depois crie um cliente OAuth do tipo App para computador.",
                    "On the consent screen, add your email as a test user. Then create an OAuth client of type Desktop app."
                ),
                BilingualText(
                    "Copie o ID e o segredo do cliente. O mesmo cliente serve para Gmail, Agenda e Drive.",
                    "Copy the client ID and secret. The same client works for Gmail, Calendar and Drive."
                ),
            ],
            helpURL: constant("https://developers.google.com/workspace/guides/configure-mcp-servers"), symbol: symbol
        )
    }

    // MARK: A key or token

    static let github = CatalogEntry(
        id: "github", name: "GitHub",
        summary: BilingualText("Repositórios, issues e pull requests", "Repositories, issues and pull requests"),
        transport: http("https://api.githubcopilot.com/mcp/"),
        auth: .header(name: "Authorization", prefix: "Bearer "), signIn: .token,
        inputs: [.init(
            kind: .token, label: BilingualText("Token de acesso pessoal", "Personal access token"),
            placeholder: "github_pat_…"
        )],
        steps: [BilingualText(
            "Crie um token de acesso pessoal em github.com/settings/tokens com acesso aos repositórios que quiser usar.",
            "Create a personal access token at github.com/settings/tokens with access to the repositories you want to use."
        )],
        helpURL: constant(
            "https://docs.github.com/en/copilot/how-tos/provide-context/use-mcp/set-up-the-github-mcp-server"
        ),
        symbol: "chevron.left.forwardslash.chevron.right"
    )

    static let obsidian = CatalogEntry(
        id: "obsidian", name: "Obsidian",
        summary: BilingualText("As notas do seu cofre, neste Mac", "The notes in your vault, on this Mac"),
        transport: http("https://127.0.0.1:27124/mcp/"),
        auth: .header(name: "Authorization", prefix: "Bearer "), signIn: .token,
        inputs: [.init(kind: .token, label: BilingualText("Chave da API", "API key"))],
        steps: [
            BilingualText(
                "No Obsidian, instale e ative o plugin Local REST API.",
                "In Obsidian, install and enable the Local REST API plugin."
            ),
            BilingualText(
                "Copie a chave em Ajustes > Local REST API e deixe o Obsidian aberto.",
                "Copy the key from Settings > Local REST API and keep Obsidian open."
            ),
        ],
        helpURL: constant("https://community.obsidian.md/plugins/obsidian-local-rest-api"), symbol: "diamond"
    )
}
