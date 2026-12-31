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
        oneClick("sentry", "Sentry", BilingualText("Erros e desempenho dos seus apps", "Errors and performance of your apps")),
        oneClick("intercom", "Intercom", BilingualText("Conversas e contatos do suporte", "Support conversations and contacts")),
        oneClick("stripe", "Stripe", BilingualText("Pagamentos, clientes e assinaturas", "Payments, customers and subscriptions")),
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
        token("github", "GitHub", BilingualText("Repositórios, issues e pull requests", "Repositories, issues and pull requests"),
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
        ]),
        token("obsidian", "Obsidian", BilingualText("As notas do seu cofre, neste Mac", "The notes in your vault, on this Mac"),
              address: "https://127.0.0.1:27124/mcp/", pattern: "[0-9a-f]{64}", steps: [
            SetupStep(
                BilingualText("Instale e ative o plugin Local REST API.", "Install and enable the Local REST API plugin."),
                page: .init(BilingualText("Abrir o Obsidian", "Open Obsidian"), url: url("obsidian://show-plugin?id=obsidian-local-rest-api"))
            ),
            SetupStep(BilingualText("Copie a chave em Ajustes > Local REST API.", "Copy the key from Settings > Local REST API.")),
        ]),
    ]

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
            helpURL: url("https://\(id).com"), symbol: "key"
        )
    }

    /// Only for the literals of this file.
    static func url(_ text: String) -> URL { URL(string: text)! }
}
