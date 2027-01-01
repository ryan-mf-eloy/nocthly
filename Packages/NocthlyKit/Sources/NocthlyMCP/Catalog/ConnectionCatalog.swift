import Foundation
import NocthlyCore

/// The services Nocthly offers by name.
public enum ConnectionCatalog {
    public static let entries: [CatalogEntry] = [
        notion, granola, linear, higgsfield, atlassian, todoist, clickUp, airtable, gitlab, sentry, postHog, intercom, stripe,
        superhuman, vidIQ, slack, gmail, googleCalendar, googleDrive, github, figma, obsidian,
    ]

    static func entries(_ registration: ServiceRegistration) -> [CatalogEntry] {
        guard registration.hasGitHub else { return entries }
        return entries.map { $0.id == github.id ? github(shipped: registration.gitHub) : $0 }
    }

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
        return known.isAt(config.transport) || entry(for: url)?.id == known.id
    }

    /// Whether `config` may sign in with the client, and the secret, of `lender`.
    static func sharesClient(_ config: ConnectionConfig, _ lender: ConnectionConfig) -> Bool {
        guard isTrusted(config), isTrusted(lender), let one = entry(id: config.catalogID), let other = entry(id: lender.catalogID),
            case .oauthClient(let mine, _) = config.auth, case .oauthClient(let theirs, _) = lender.auth
        else { return false }
        return one.sharesClient(with: other) && mine == theirs
    }

    /// What a service has to be told with each request, besides the key.
    static func headers(for config: ConnectionConfig) -> [String: String] {
        guard isTrusted(config) else { return [:] }
        return switch config.catalogID {
        // The usual tools, and those of the workflow runs. A name GitHub does not know is ignored, and a tool the token does
        // not allow answers so: https://github.com/github/github-mcp-server/blob/main/docs/remote-server.md
        case github.id: ["X-MCP-Toolsets": "default,actions"]
        // Hundreds of tools behind two, one of which only reads. Without the second header there is one, and every question
        // would need a yes: https://posthog.com/docs/model-context-protocol/tools
        case postHog.id: ["x-posthog-mcp-mode": "cli", "x-posthog-split-writes": "true"]
        default: [:]
        }
    }

    private static func trimmed(_ path: String) -> String {
        path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}

extension ConnectionCatalog {
    private static func http(_ address: String) -> ConnectionTransport { .http(url: constant(address)) }

    /// Only for the literals below, which the tests load.
    private static func constant(_ address: String) -> URL { URL(string: address)! }

    /// The names the services themselves use, so they are easy to find there.
    private static func client(id: String, secret: String) -> [CatalogEntry.Input] {
        [
            CatalogEntry.Input(kind: .clientID, label: BilingualText("Client ID", "Client ID"), pattern: id),
            CatalogEntry.Input(kind: .clientSecret, label: BilingualText("Client Secret", "Client Secret"), pattern: secret),
        ]
    }

    private static func page(_ service: String, _ address: String) -> SetupStep.Page {
        SetupStep.Page(BilingualText("Abrir o \(service)", "Open \(service)"), url: constant(address))
    }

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

    static let atlassian = CatalogEntry(
        id: "atlassian", name: "Atlassian",
        summary: BilingualText("Jira, Confluence e busca", "Jira, Confluence and search"),
        transport: http("https://mcp.atlassian.com/v2/mcp"), auth: .oauth, signIn: .oneClick,
        helpURL: constant("https://support.atlassian.com/atlassian-ai-gateway/docs/get-started-with-the-atlassian-remote-mcp-server/"), symbol: "square.stack.3d.up"
    )

    static let todoist = CatalogEntry(
        id: "todoist", name: "Todoist",
        summary: BilingualText("Tarefas, projetos e prazos", "Tasks, projects and due dates"),
        transport: http("https://ai.todoist.net/mcp"), auth: .oauth, signIn: .oneClick,
        helpURL: constant("https://github.com/Doist/todoist-mcp"), symbol: "checkmark.circle"
    )

    static let clickUp = CatalogEntry(
        id: "clickup", name: "ClickUp",
        summary: BilingualText("Tarefas, listas e documentos", "Tasks, lists and docs"),
        transport: http("https://mcp.clickup.com/mcp"), auth: .oauth, signIn: .oneClick,
        helpURL: constant("https://developer.clickup.com/docs/connect-an-ai-assistant-to-clickups-mcp-server"), symbol: "checklist"
    )

    static let airtable = CatalogEntry(
        id: "airtable", name: "Airtable",
        summary: BilingualText("Bases, tabelas e registros", "Bases, tables and records"),
        transport: http("https://mcp.airtable.com/mcp"), auth: .oauth, signIn: .oneClick,
        helpURL: constant("https://support.airtable.com/docs/using-the-airtable-mcp-server"), symbol: "tablecells"
    )

    static let sentry = CatalogEntry(
        id: "sentry", name: "Sentry",
        summary: BilingualText("Erros e desempenho dos seus apps", "Errors and performance of your apps"),
        transport: http("https://mcp.sentry.dev/mcp"), auth: .oauth, signIn: .oneClick,
        helpURL: constant("https://mcp.sentry.dev"), symbol: "ladybug"
    )

    static let intercom = CatalogEntry(
        id: "intercom", name: "Intercom",
        summary: BilingualText("Conversas e contatos do suporte", "Support conversations and contacts"),
        transport: http("https://mcp.intercom.com/mcp"), auth: .oauth, signIn: .oneClick,
        helpURL: constant("https://developers.intercom.com/docs/guides/mcp"), symbol: "bubble.left.and.bubble.right"
    )

    static let stripe = CatalogEntry(
        id: "stripe", name: "Stripe",
        summary: BilingualText("Pagamentos, clientes e assinaturas", "Payments, customers and subscriptions"),
        transport: http("https://mcp.stripe.com"), auth: .oauth, signIn: .oneClick,
        helpURL: constant("https://docs.stripe.com/mcp"), symbol: "creditcard"
    )

    static let gitlab = CatalogEntry(
        id: "gitlab", name: "GitLab",
        summary: BilingualText("Projetos, issues e merge requests", "Projects, issues and merge requests"),
        transport: http("https://gitlab.com/api/v4/mcp"), auth: .oauth, signIn: .oneClick,
        helpURL: constant("https://docs.gitlab.com/user/model_context_protocol/mcp_server/"), symbol: "chevron.left.forwardslash.chevron.right"
    )

    static let superhuman = CatalogEntry(
        id: "superhuman", name: "Superhuman",
        summary: BilingualText("E-mails, rascunhos e agenda", "Email, drafts and calendar"),
        transport: http("https://mcp.mail.superhuman.com/mcp"), auth: .oauth, signIn: .oneClick,
        helpURL: constant("https://help.superhuman.com/hc/en-us/articles/46005696690317-Superhuman-Mail-MCP-Server"), symbol: "envelope"
    )

    static let postHog = CatalogEntry(
        id: "posthog", name: "PostHog",
        summary: BilingualText("Métricas, funis e flags do seu produto", "Metrics, funnels and flags of your product"),
        transport: http("https://mcp.posthog.com/mcp"), auth: .oauth, signIn: .oneClick,
        helpURL: constant("https://posthog.com/docs/model-context-protocol"), symbol: "chart.bar"
    )

    static let vidIQ = CatalogEntry(
        id: "vidiq", name: "vidIQ",
        summary: BilingualText("Canais, vídeos e ideias para o YouTube", "Channels, videos and ideas for YouTube"),
        transport: http("https://mcp.vidiq.com/mcp"), auth: .oauth, signIn: .oneClick,
        helpURL: constant("https://support.vidiq.com/en/articles/15082430-vidiq-mcp"), symbol: "play.rectangle"
    )

    // MARK: The person's own OAuth client

    private static let slackScopes = [
        "search:read.public", "search:read.private", "search:read.mpim", "search:read.im", "search:read.files",
        "search:read.users", "channels:history", "groups:history", "mpim:history", "im:history", "channels:read",
        "groups:read", "mpim:read", "im:read", "users:read", "chat:write", "canvases:read",
    ]

    /// Slack creates the app from the description in the link, so the redirect address, the scopes and the MCP switch
    /// do not have to be set one by one. See https://docs.slack.dev/app-manifests
    private static let slackApp: String = {
        let scopes = slackScopes.map { "\"\($0)\"" }.joined(separator: ",")
        let manifest = """
            {"display_information":{"name":"Nocthly"},\
            "oauth_config":{"redirect_urls":["http://127.0.0.1"],"scopes":{"user":[\(scopes)]}},\
            "settings":{"is_mcp_enabled":true}}
            """
        let encoded = manifest.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return "https://api.slack.com/apps?new_app=1&manifest_json=\(encoded)"
    }()

    static let slack = CatalogEntry(
        id: "slack", name: "Slack",
        summary: BilingualText("Canais, conversas e busca", "Channels, conversations and search"),
        transport: http("https://mcp.slack.com/mcp"),
        auth: .oauthClient(clientID: "", scopes: slackScopes),
        signIn: .ownClient, inputs: client(id: #"\d{6,}\.\d{6,}"#, secret: "[0-9a-f]{32}"),
        steps: [
            SetupStep(
                BilingualText("Escolha o workspace e clique em Create.", "Choose the workspace and click Create."),
                page: page("Slack", slackApp)
            ),
            SetupStep(BilingualText(
                "Copie o Client ID e o Client Secret da página do app.",
                "Copy the Client ID and Client Secret from the app's page."
            )),
        ],
        helpURL: constant("https://docs.slack.dev/ai/slack-mcp-server/connect-to-harnesses"), symbol: "number"
    )

    private static let githubSummary = BilingualText("Repositórios, issues e pull requests", "Repositories, issues and pull requests")
    private static let githubServer = http("https://api.githubcopilot.com/mcp/")
    private static let githubHelp = constant(
        "https://docs.github.com/en/copilot/how-tos/provide-context/use-mcp/set-up-the-github-mcp-server"
    )
    private static let githubSymbol = "chevron.left.forwardslash.chevron.right"

    /// GitHub registers no app by itself, so signing in takes the one that came with this copy or one that the person makes.
    /// - Parameter shipped: the client ID of this copy. Its secret goes from the registration to the keychain.
    static func github(shipped: String?) -> CatalogEntry {
        CatalogEntry(
            id: "github", name: "GitHub", summary: githubSummary, transport: githubServer,
            auth: .oauthClient(clientID: shipped ?? "", scopes: ["repo", "read:org", "read:user"]),
            signIn: shipped == nil ? .ownClient : .oneClick,
            inputs: shipped == nil ? client(id: #"(Ov|Iv)[0-9A-Za-z.]{14,}|[0-9a-f]{20}"#, secret: "[0-9a-f]{40}") : [],
            steps: shipped == nil ? [
                SetupStep(
                    BilingualText("Crie no GitHub o app que vai entrar por você.", "Create the app at GitHub that signs you in."),
                    page: page("GitHub", "https://github.com/settings/applications/new")
                ),
                SetupStep(
                    BilingualText(
                        "Cole os três campos, na ordem, e clique em Register application.",
                        "Paste the three fields, in order, and click Register application."
                    ),
                    // The port may be any other when the app signs in, and the path may not:
                    // https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps#loopback-redirect-urls
                    copies: ["Nocthly", "https://github.com", "http://127.0.0.1\(LoopbackListener.path)"]
                ),
                SetupStep(BilingualText(
                    "Clique em Generate a new client secret. Copie o Client ID e o segredo.",
                    "Click Generate a new client secret. Copy the Client ID and the secret."
                )),
            ] : [],
            helpURL: githubHelp, symbol: githubSymbol, ways: [githubByToken]
        )
    }

    static let github = github(shipped: nil)

    static let gmail = google(
        id: "gmail", name: "Gmail", host: "gmailmcp",
        summary: BilingualText("Leitura, busca e rascunhos de e-mail", "Read, search and draft email"),
        scopes: ["https://www.googleapis.com/auth/gmail.modify"], symbol: "envelope"
    )

    static let googleCalendar = google(
        id: "google-calendar", name: "Google Calendar", host: "calendarmcp",
        summary: BilingualText("Eventos e horários livres", "Events and free time"),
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
        scopes: ["https://www.googleapis.com/auth/drive.readonly", "https://www.googleapis.com/auth/drive.file"],
        symbol: "folder"
    )

    /// Google's page for a client of one's own account: it makes the project, turns on the APIs and the MCP servers of
    /// Workspace and creates the client, with no consent screen to fill in. One client serves all three.
    private static let googleApp =
        "https://console.cloud.google.com/auth/overview/personal?apis=ws,wsmcp,tasksmcp&clientType=desktop&isAgent=true"

    private static func google(
        id: String, name: String, host: String, summary: BilingualText, scopes: [String], symbol: String
    ) -> CatalogEntry {
        CatalogEntry(
            id: id, name: name, summary: summary, transport: http("https://\(host).googleapis.com/mcp/v1"),
            auth: .oauthClient(clientID: "", scopes: scopes), signIn: .ownClient,
            inputs: client(id: #"[0-9a-z-]+\.apps\.googleusercontent\.com"#, secret: #"GOCSPX-[\w-]{16,}"#),
            steps: [
                SetupStep(
                    BilingualText(
                        "Cole o nome, aceite os termos e clique em Continue.",
                        "Paste the name, accept the terms and click Continue."
                    ),
                    page: page("Google Cloud", googleApp), copies: ["Nocthly"]
                ),
                SetupStep(BilingualText(
                    "Copie o Client ID e o Client Secret, ou baixe o JSON.",
                    "Copy the Client ID and Client Secret, or download the JSON."
                )),
            ],
            helpURL: constant("https://developers.google.com/workspace/guides/configure-mcp-servers"), symbol: symbol
        )
    }

    // MARK: A key or token

    /// GitHub's page for a token, with the permissions chosen. All of it can be changed there.
    /// https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens
    private static func githubToken(_ permissions: String) -> SetupStep.Page {
        page("GitHub", "https://github.com/settings/personal-access-tokens/new?name=Nocthly&expires_in=90&\(permissions)")
    }

    private static let githubByToken = CatalogEntry(
        id: "github", name: "GitHub",
        summary: githubSummary,
        transport: githubServer,
        auth: .header(name: "Authorization", prefix: "Bearer "), signIn: .token,
        inputs: [.init(
            kind: .token, label: BilingualText("Token", "Token"), placeholder: "github_pat_…",
            pattern: #"(github_pat_|gh[a-z]_)\w{20,}"#
        )],
        steps: [
            SetupStep(
                BilingualText(
                    "Escolha os repositórios e clique em Generate token.",
                    "Choose the repositories and click Generate token."
                ),
                choices: [
                    SetupStep.Choice(
                        BilingualText("Ler e comentar", "Read and comment"),
                        detail: BilingualText(
                            "Lê o código. Cria e comenta issues e pull requests.", "Reads code. Creates and comments on issues and pull requests."
                        ),
                        page: githubToken("contents=read&issues=write&pull_requests=write")
                    ),
                    SetupStep.Choice(
                        BilingualText("Também merge e CI", "Merge and CI too"),
                        detail: BilingualText(
                            "Grava no código: faz merge e roda o CI de novo, com a sua aprovação.",
                            "Writes to the code: merges and runs CI again, with your approval."
                        ),
                        page: githubToken("contents=write&issues=write&pull_requests=write&actions=write")
                    ),
                ]
            ),
            SetupStep(BilingualText("Copie o token que o GitHub mostra.", "Copy the token GitHub shows.")),
        ],
        helpURL: githubHelp, symbol: githubSymbol
    )

    private static let figmaSummary = BilingualText("Arquivos, quadros e comentários", "Files, frames and comments")
    private static let figmaHelp = constant("https://developers.figma.com/docs/rest-api/personal-access-tokens/")

    /// Figma's server on the web only takes the apps in its catalogue. A token opens the same files on any plan: see `FigmaServer`.
    static let figma = CatalogEntry(
        id: "figma", name: "Figma", summary: figmaSummary, transport: http(FigmaServer.address),
        auth: .header(name: "X-Figma-Token", prefix: ""), signIn: .token,
        inputs: [.init(kind: .token, label: BilingualText("Token", "Token"), placeholder: "figd_…", pattern: #"figd_[\w-]{20,}"#)],
        steps: [
            SetupStep(
                BilingualText(
                    "Em Security, clique em Generate new token. Marque leitura em tudo e escrita em Comments.",
                    "Under Security, click Generate new token. Turn on read for everything and write for Comments."
                ),
                page: page("Figma", "https://www.figma.com/settings")
            ),
            SetupStep(BilingualText("Copie o token que o Figma mostra.", "Copy the token Figma shows.")),
        ],
        helpURL: figmaHelp, symbol: "paintpalette", ways: [figmaByApp]
    )

    /// The app of Figma on this Mac has a server of its own, for who has Dev Mode.
    private static let figmaByApp = CatalogEntry(
        id: "figma", name: "Figma", summary: figmaSummary, transport: http("http://127.0.0.1:3845/mcp"), auth: .none, signIn: .oneClick,
        steps: [
            SetupStep(
                BilingualText("Abra um arquivo no app do Figma e entre no Dev Mode.", "Open a file in the Figma app and turn on Dev Mode."),
                page: page("Figma", "figma://")
            ),
            SetupStep(BilingualText(
                "No painel da direita, ligue o servidor MCP (Enable desktop MCP server).", "In the panel on the right, click Enable desktop MCP server."
            )),
        ],
        helpURL: constant("https://developers.figma.com/docs/figma-mcp-server/local-server-installation/"), symbol: "paintpalette"
    )

    static let obsidian = CatalogEntry(
        id: "obsidian", name: "Obsidian",
        summary: BilingualText("As notas do seu cofre, neste Mac", "The notes in your vault, on this Mac"),
        transport: http("https://127.0.0.1:27124/mcp/"),
        auth: .header(name: "Authorization", prefix: "Bearer "), signIn: .token,
        inputs: [.init(kind: .token, label: BilingualText("Chave", "Key"), pattern: "[0-9a-f]{64}")],
        steps: [
            SetupStep(
                BilingualText(
                    "Instale e ative o plugin Local REST API.", "Install and enable the Local REST API plugin."
                ),
                page: page("Obsidian", "obsidian://show-plugin?id=obsidian-local-rest-api")
            ),
            SetupStep(BilingualText(
                "Copie a chave em Ajustes > Local REST API.", "Copy the key from Settings > Local REST API."
            )),
        ],
        helpURL: constant("https://community.obsidian.md/plugins/obsidian-local-rest-api"), symbol: "diamond", isPerVault: true
    )
}
