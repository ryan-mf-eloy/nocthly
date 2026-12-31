import Foundation
import NocthlyCore

/// The services of the real catalogue, which lives in a module this one cannot see. Only scenes and tests use it.
nonisolated enum SampleCatalog {
    static let entries: [CatalogEntry] = [
        oneClick("notion", "Notion", BilingualText("Páginas, bancos de dados e busca", "Pages, databases and search")),
        oneClick("granola", "Granola", BilingualText("Notas e transcrições das suas reuniões", "Notes and transcripts of your meetings")),
        oneClick("linear", "Linear", BilingualText("Tarefas, projetos e ciclos", "Issues, projects and cycles")),
        oneClick("higgsfield", "Higgsfield", BilingualText("Imagens e vídeos gerados por IA", "AI-generated images and videos")),
        ownClient("slack", "Slack", BilingualText("Canais, conversas e busca", "Channels, conversations and search"), steps: [
            BilingualText("Crie um app interno em api.slack.com/apps e, em Agents, ligue o servidor MCP.",
                          "Create an internal app at api.slack.com/apps and, under Agents, turn on the MCP server."),
            BilingualText("Em OAuth & Permissions, adicione http://127.0.0.1 às Redirect URLs e os escopos de usuário.",
                          "Under OAuth & Permissions, add http://127.0.0.1 to the Redirect URLs, and the user scopes."),
            BilingualText("Copie o Client ID e o Client Secret de Basic Information.",
                          "Copy the Client ID and Client Secret from Basic Information."),
        ]),
        ownClient("gmail", "Gmail", BilingualText("Leitura, busca e rascunhos de e-mail", "Read, search and draft email"), steps: google),
        ownClient("google-calendar", "Google Calendar", BilingualText("Eventos e horários livres", "Events and free time"), steps: google),
        ownClient("google-drive", "Google Drive", BilingualText("Arquivos, documentos e busca", "Files, documents and search"), steps: google),
        token("github", "GitHub", BilingualText("Repositórios, issues e pull requests", "Repositories, issues and pull requests"),
              address: "https://api.githubcopilot.com/mcp/", label: BilingualText("Token de acesso pessoal", "Personal access token"),
              placeholder: "github_pat_…", steps: [
            BilingualText("Crie um token de acesso pessoal em github.com/settings/tokens com acesso aos repositórios que quiser usar.",
                          "Create a personal access token at github.com/settings/tokens with access to the repositories you want to use."),
        ]),
        token("obsidian", "Obsidian", BilingualText("As notas do seu cofre, neste Mac", "The notes in your vault, on this Mac"),
              address: "https://127.0.0.1:27124/mcp/", label: BilingualText("Chave da API", "API key"), steps: [
            BilingualText("No Obsidian, instale e ative o plugin Local REST API.",
                          "In Obsidian, install and enable the Local REST API plugin."),
            BilingualText("Copie a chave em Ajustes > Local REST API e deixe o Obsidian aberto.",
                          "Copy the key from Settings > Local REST API and keep Obsidian open."),
        ]),
    ]

    static func entry(_ id: String) -> CatalogEntry {
        // Only called with the ids above.
        entries.first { $0.id == id }!
    }

    private static let google = [
        BilingualText("No Google Cloud, crie um projeto e ative a API e o servidor MCP.",
                      "In Google Cloud, create a project and enable the API and the MCP server."),
        BilingualText("Na tela de consentimento, ponha seu e-mail como usuário de teste. Depois crie um cliente OAuth do tipo App para computador.",
                      "On the consent screen, add your email as a test user. Then create an OAuth client of type Desktop app."),
        BilingualText("Copie o ID e o segredo do cliente. O mesmo cliente serve para Gmail, Agenda e Drive.",
                      "Copy the client ID and secret. The same client works for Gmail, Calendar and Drive."),
    ]

    private static func oneClick(_ id: String, _ name: String, _ summary: BilingualText) -> CatalogEntry {
        CatalogEntry(
            id: id, name: name, summary: summary, transport: .http(url: url("https://mcp.\(id).com/mcp")), auth: .oauth,
            signIn: .oneClick, helpURL: url("https://\(id).com"), symbol: "bolt"
        )
    }

    private static func ownClient(_ id: String, _ name: String, _ summary: BilingualText, steps: [BilingualText]) -> CatalogEntry {
        CatalogEntry(
            id: id, name: name, summary: summary, transport: .http(url: url("https://mcp.\(id).com/mcp")),
            auth: .oauthClient(clientID: "", scopes: ["read"]), signIn: .ownClient,
            inputs: [
                .init(kind: .clientID, label: BilingualText("ID do cliente", "Client ID")),
                .init(kind: .clientSecret, label: BilingualText("Segredo do cliente", "Client secret")),
            ],
            steps: steps, helpURL: url("https://\(id).com"), symbol: "number"
        )
    }

    private static func token(
        _ id: String, _ name: String, _ summary: BilingualText, address: String, label: BilingualText,
        placeholder: String = "", steps: [BilingualText]
    ) -> CatalogEntry {
        CatalogEntry(
            id: id, name: name, summary: summary, transport: .http(url: url(address)),
            auth: .header(name: "Authorization", prefix: "Bearer "), signIn: .token,
            inputs: [.init(kind: .token, label: label, placeholder: placeholder)], steps: steps,
            helpURL: url("https://\(id).com"), symbol: "key"
        )
    }

    /// Only for the literals of this file.
    private static func url(_ text: String) -> URL { URL(string: text)! }
}
