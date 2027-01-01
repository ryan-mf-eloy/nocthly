import Foundation
import NocthlyCore

/// The services of the real catalogue, which lives in a module this one cannot see. Only scenes and tests use it.
nonisolated enum SampleCatalog {
    static let entries: [CatalogEntry] = [
        oneClick("notion", "Notion", BilingualText("Páginas, bancos de dados e busca", "Pages, databases and search")),
        oneClick("granola", "Granola", BilingualText("Notas e transcrições das suas reuniões", "Notes and transcripts of your meetings")),
        oneClick("linear", "Linear", BilingualText("Tarefas, projetos e ciclos", "Issues, projects and cycles")),
        oneClick("higgsfield", "Higgsfield", BilingualText("Imagens e vídeos gerados por IA", "AI-generated images and videos")),
        oneClick("atlassian", "Atlassian", BilingualText("Jira, Confluence e busca", "Jira, Confluence and search")),
        oneClick("todoist", "Todoist", BilingualText("Tarefas, projetos e prazos", "Tasks, projects and due dates")),
        oneClick("clickup", "ClickUp", BilingualText("Tarefas, listas e documentos", "Tasks, lists and docs")),
        oneClick("airtable", "Airtable", BilingualText("Bases, tabelas e registros", "Bases, tables and records")),
        oneClick("gitlab", "GitLab", BilingualText("Projetos, issues e merge requests", "Projects, issues and merge requests")),
        oneClick("sentry", "Sentry", BilingualText("Erros e desempenho dos seus apps", "Errors and performance of your apps")),
        oneClick("posthog", "PostHog", BilingualText("Métricas, funis e flags do seu produto", "Metrics, funnels and flags of your product")),
        oneClick("intercom", "Intercom", BilingualText("Conversas e contatos do suporte", "Support conversations and contacts")),
        oneClick("stripe", "Stripe", BilingualText("Pagamentos, clientes e assinaturas", "Payments, customers and subscriptions")),
        oneClick("superhuman", "Superhuman", BilingualText("E-mails, rascunhos e agenda", "Email, drafts and calendar")),
        oneClick("vidiq", "vidIQ", BilingualText("Canais, vídeos e ideias para o YouTube", "Channels, videos and ideas for YouTube")),
        ownClient("slack", "Slack", BilingualText("Canais, conversas e busca", "Channels, conversations and search"), steps: [
            SetupStep(
                BilingualText("Escolha o workspace e clique em Create.", "Choose the workspace and click Create."),
                page: .init(BilingualText("Abrir o Slack", "Open Slack"), url: url("https://api.slack.com/apps?new_app=1"))
            ),
            SetupStep(BilingualText("Copie o Client ID e o Client Secret da página do app.",
                                    "Copy the Client ID and Client Secret from the app's page.")),
        ], id: #"\d{6,}\.\d{6,}"#, secret: "[0-9a-f]{32}"),
        google("gmail", "Gmail", BilingualText("Leitura, busca e rascunhos de e-mail", "Read, search and draft email")),
        google("google-calendar", "Google Calendar", BilingualText("Eventos e horários livres", "Events and free time")),
        google("google-drive", "Google Drive", BilingualText("Arquivos, documentos e busca", "Files, documents and search")),
        gitHub(shipped: false),
        figma,
        token("obsidian", "Obsidian", BilingualText("As notas do seu cofre, neste Mac", "The notes in your vault, on this Mac"),
              address: "https://127.0.0.1:27124/mcp/", pattern: "[0-9a-f]{64}", steps: [
            SetupStep(
                BilingualText("Instale e ative o plugin Local REST API.", "Install and enable the Local REST API plugin."),
                page: .init(BilingualText("Abrir o Obsidian", "Open Obsidian"), url: url("obsidian://show-plugin?id=obsidian-local-rest-api"))
            ),
            SetupStep(BilingualText("Copie a chave em Ajustes > Local REST API.", "Copy the key from Settings > Local REST API.")),
        ]),
    ]

    private static var figma: CatalogEntry {
        let summary = BilingualText("Arquivos, quadros e comentários", "Files, frames and comments"), open = BilingualText("Abrir o Figma", "Open Figma")
        var entry = token("figma", "Figma", summary, address: "https://api.figma.com/v1", pattern: #"figd_[\w-]{20,}"#, steps: [
            SetupStep(
                BilingualText(
                    "Em Security, clique em Generate new token. Marque leitura em tudo e escrita em Comments.",
                    "Under Security, click Generate new token. Turn on read for everything and write for Comments."
                ),
                page: .init(open, url: url("https://www.figma.com/settings"))
            ),
            SetupStep(BilingualText("Copie o token que o Figma mostra.", "Copy the token Figma shows.")),
        ])
        entry.auth = .header(name: "X-Figma-Token", prefix: "")
        var app = oneClick("figma", "Figma", summary)
        app.transport = .http(url: url("http://127.0.0.1:3845/mcp"))
        app.auth = .none
        app.steps = [
            SetupStep(
                BilingualText("Abra um arquivo no app do Figma e entre no Dev Mode.", "Open a file in the Figma app and turn on Dev Mode."),
                page: .init(open, url: url("figma://"))
            ),
            SetupStep(BilingualText(
                "No painel da direita, ligue o servidor MCP (Enable desktop MCP server).", "In the panel on the right, click Enable desktop MCP server."
            )),
        ]
        entry.ways = [app]
        return entry
    }

    /// - Parameter shipped: whether this copy came with an app of its own for signing in.
    static func gitHub(shipped: Bool) -> CatalogEntry {
        var entry = ownClient("github", "GitHub", gitHubSummary, steps: shipped ? [] : [
            SetupStep(
                BilingualText("Crie no GitHub o app que vai entrar por você.", "Create the app at GitHub that signs you in."),
                page: .init(openGitHub, url: url("https://github.com/settings/applications/new"))
            ),
            SetupStep(
                BilingualText(
                    "Cole os três campos, na ordem, e clique em Register application.", "Paste the three fields, in order, and click Register application."
                ),
                copies: ["Nocthly", "https://github.com", "http://127.0.0.1/callback"]
            ),
            SetupStep(BilingualText(
                "Clique em Generate a new client secret. Copie o Client ID e o segredo.",
                "Click Generate a new client secret. Copy the Client ID and the secret."
            )),
        ], id: "Ov23li[0-9A-Za-z]{14}", secret: "[0-9a-f]{40}")
        if shipped { (entry.signIn, entry.inputs, entry.auth) = (.oneClick, [], .oauthClient(clientID: "Ov23liNocthly", scopes: ["repo"])) }
        entry.transport = gitHubByToken.transport
        entry.ways = [gitHubByToken]
        return entry
    }

    static let gitHubByToken = token(
        "github", "GitHub", gitHubSummary,
        address: "https://api.githubcopilot.com/mcp/", pattern: #"github_pat_\w{20,}"#, steps: [
        SetupStep(
            BilingualText("Escolha os repositórios e clique em Generate token.", "Choose the repositories and click Generate token."),
            choices: [
                .init(
                    BilingualText("Ler e comentar", "Read and comment"),
                    detail: BilingualText("Lê o código, escreve em issues e pull requests.", "Reads the code, writes in issues and pull requests."),
                    page: .init(openGitHub, url: url("https://github.com/settings/personal-access-tokens/new"))
                ),
                .init(
                    BilingualText("Também merge e CI", "Merge and CI too"),
                    detail: BilingualText(
                        "Grava no código: faz merge e roda o CI de novo, com a sua aprovação.",
                        "Writes to the code: merges and runs CI again, with your approval."
                    ),
                    page: .init(openGitHub, url: url("https://github.com/settings/personal-access-tokens/new?contents=write"))
                ),
            ]
        ),
        SetupStep(BilingualText("Copie o token que o GitHub mostra.", "Copy the token GitHub shows.")),
    ])

    private static let gitHubSummary = BilingualText("Repositórios, issues e pull requests", "Repositories, issues and pull requests")
    private static let openGitHub = BilingualText("Abrir o GitHub", "Open GitHub")

    static func entry(_ id: String) -> CatalogEntry {
        // Only called with the ids above.
        entries.first { $0.id == id }!
    }

    private static func google(_ id: String, _ name: String, _ summary: BilingualText) -> CatalogEntry {
        ownClient(id, name, summary, steps: [
            SetupStep(
                BilingualText("Cole o nome, aceite os termos e clique em Continue.", "Paste the name, accept the terms and click Continue."),
                page: .init(BilingualText("Abrir o Google Cloud", "Open Google Cloud"), url: url("https://console.cloud.google.com/auth/overview/personal")),
                copies: ["Nocthly"]
            ),
            SetupStep(BilingualText("Copie o Client ID e o Client Secret, ou baixe o JSON.",
                                    "Copy the Client ID and Client Secret, or download the JSON.")),
        ], id: #"[0-9a-z-]+\.apps\.googleusercontent\.com"#, secret: #"GOCSPX-[\w-]{16,}"#)
    }

    private static func oneClick(_ id: String, _ name: String, _ summary: BilingualText) -> CatalogEntry {
        CatalogEntry(
            id: id, name: name, summary: summary, transport: .http(url: url("https://mcp.\(id).com/mcp")), auth: .oauth,
            signIn: .oneClick, helpURL: url("https://\(id).com"), symbol: "bolt"
        )
    }

    private static func ownClient(
        _ service: String, _ name: String, _ summary: BilingualText, steps: [SetupStep], id: String, secret: String
    ) -> CatalogEntry {
        CatalogEntry(
            id: service, name: name, summary: summary, transport: .http(url: url("https://mcp.\(service).com/mcp")),
            auth: .oauthClient(clientID: "", scopes: ["read"]), signIn: .ownClient,
            inputs: [
                .init(kind: .clientID, label: BilingualText("Client ID", "Client ID"), pattern: id),
                .init(kind: .clientSecret, label: BilingualText("Client Secret", "Client Secret"), pattern: secret),
            ],
            steps: steps, helpURL: url("https://\(service).com"), symbol: "number"
        )
    }

    private static func token(
        _ id: String, _ name: String, _ summary: BilingualText, address: String, pattern: String, steps: [SetupStep]
    ) -> CatalogEntry {
        CatalogEntry(
            id: id, name: name, summary: summary, transport: .http(url: url(address)),
            auth: .header(name: "Authorization", prefix: "Bearer "), signIn: .token,
            inputs: [.init(kind: .token, label: BilingualText("Chave", "Key"), pattern: pattern)], steps: steps,
            helpURL: url("https://\(id).com"), symbol: "key", isPerVault: id == "obsidian"
        )
    }

    /// Only for the literals of this file.
    static func url(_ text: String) -> URL { URL(string: text)! }
}
