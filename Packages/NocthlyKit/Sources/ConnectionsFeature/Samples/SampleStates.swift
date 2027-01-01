import Foundation
import NocthlyCore

/// A person's connections in the states they can be in, for the scenes and the tests.
nonisolated enum SampleStates {
    static var notion: ConnectionState {
        state("notion", id: 1, tools: [
            ("notion-search", L("Buscar no workspace", "Search the workspace"),
             L("Procura páginas, bancos de dados e comentários por significado.", "Finds pages, databases and comments by meaning."), .read),
            ("notion-fetch", L("Abrir uma página", "Open a page"),
             L("Lê o conteúdo de uma página ou de um banco de dados.", "Reads the content of a page or a database."), .read),
            ("notion-get-comments", L("Ler comentários", "Read comments"),
             L("Lista as conversas de uma página.", "Lists the discussions of a page."), .read),
            ("notion-create-pages", L("Criar páginas", "Create pages"),
             L("Cria uma ou mais páginas com título e conteúdo.", "Creates one or more pages with a title and content."), .write),
            ("notion-update-page", L("Editar uma página", "Edit a page"),
             L("Muda as propriedades ou o texto de uma página.", "Changes the properties or the text of a page."), .write),
            ("notion-create-comment", L("Comentar", "Comment"),
             L("Escreve um comentário em uma página.", "Writes a comment on a page."), .write),
            ("notion-move-pages", L("Mover páginas", "Move pages"),
             L("Leva páginas para outro lugar do workspace.", "Takes pages to another place in the workspace."), .write),
            ("notion-duplicate-page", L("Duplicar uma página", "Duplicate a page"),
             L("Faz uma cópia de uma página.", "Makes a copy of a page."), .write),
            ("notion-delete-pages", L("Apagar páginas", "Delete pages"),
             L("Manda páginas para a lixeira.", "Sends pages to the trash."), .destructive),
        ])
    }

    static var granola: ConnectionState {
        state("granola", id: 2, tools: [
            ("search_meetings", L("Buscar reuniões", "Search meetings"), "", .read),
            ("get_transcript", L("Ler a transcrição", "Read the transcript"), "", .read),
        ])
    }

    static var github: ConnectionState {
        var github = state("github", id: 3, status: .failed(message: L(
            "O servidor recusou a chave. Confira se ela está certa.", "The server refused the key. Check that it is right."
        )))
        github.config.auth = SampleCatalog.gitHubByToken.auth
        return github
    }

    static var linear: ConnectionState { state("linear", id: 4, status: .authorizing) }

    static var gmail: ConnectionState {
        state("gmail", id: 7, status: .failed(message: L("Entre de novo para continuar.", "Sign in again to continue.")))
    }

    static var obsidian: ConnectionState {
        state("obsidian", id: 8, status: .failed(message: L(
            "O servidor não está aberto. Se for um app deste Mac, abra-o e tente de novo.",
            "The server is not running. If it is an app on this Mac, open it and try again."
        )))
    }

    static var vault: ConnectionState {
        var state = state("obsidian", id: 31, status: .connected(toolCount: 12))
        state.config.account = SampleVaults.list[0].name
        return state
    }

    static var slack: ConnectionState {
        var state = state("slack", id: 5, status: .disconnected)
        state.config.isEnabled = false
        return state
    }

    /// A program on this Mac, which nobody vouches for.
    static var files: ConnectionState {
        let id = uuid(6)
        let config = ConnectionConfig(
            id: id, name: L("Arquivos do projeto", "Project files"),
            transport: .stdio(
                command: "npx", arguments: ["-y", "@modelcontextprotocol/server-filesystem", "/Users/ana/Projetos"],
                environment: ["LOG_LEVEL": "••••••"]
            ),
            policies: ["move_file": .block]
        )
        return ConnectionState(config: config, status: .connected(toolCount: 4), tools: [
            tool("read_file", L("Ler um arquivo", "Read a file"), L("Lê o texto de um arquivo.", "Reads the text of a file."), .read, id, "files"),
            tool("write_file", L("Gravar um arquivo", "Write a file"), L("Cria ou substitui um arquivo.", "Creates or replaces a file."), .write, id, "files"),
            tool("move_file", L("Mover um arquivo", "Move a file"), L("Move ou renomeia.", "Moves or renames."), .write, id, "files"),
            tool("delete_file", L("Apagar um arquivo", "Delete a file"), L("Apaga de vez.", "Deletes for good."), .destructive, id, "files"),
        ])
    }

    /// Two people at Google, the second one with a name for it.
    static var gmails: [ConnectionState] {
        [account("gmail", id: 7, "ana@exemplo.com"), account("gmail", id: 21, "ana@acme.exemplo", name: L("Trabalho", "Work"))]
    }

    /// Two at a service that does not say whose account it is.
    static var linears: [ConnectionState] { [account("linear", id: 4, nil), account("linear", id: 22, nil, name: "Linear 2")] }

    /// As after some months of use.
    static var many: [ConnectionState] {
        var work = gmails[1]
        work.status = gmail.status
        return [notion, granola, gmails[0], work, github] + linears + ["google-calendar", "google-drive", "atlassian", "todoist"].enumerated()
            .map { account($1, id: 30 + $0, "ana@exemplo.com") } + [files, slack]
    }

    private static func account(_ service: String, id: Int, _ account: String?, name: String? = nil) -> ConnectionState {
        var state = state(service, id: id, tools: [("search", L("Buscar", "Search"), "", .read)])
        state.config.account = account
        if let name { state.config.name = name }
        if case .oauthClient(_, let scopes) = state.config.auth {
            state.config.auth = .oauthClient(clientID: "123456789012-abc.apps.googleusercontent.com", scopes: scopes)
        }
        return state
    }

    static var all: [ConnectionState] { [notion, granola, gmail, linear, obsidian, files, slack] }

    /// With no internet, what is on this Mac goes on working.
    static var offline: [ConnectionState] {
        [notion, granola, linear, files].map { state in
            var state = state
            if case .http = state.config.transport {
                state.status = .failed(message: L("Sem conexão com a internet.", "No internet connection."))
            }
            return state
        }
    }

    /// The Mac has to ask the person before it gives what each of them needs.
    static var secretsClosed: [ConnectionState] {
        [notion, granola, linear, files].map { state in
            var state = state
            state.status = .failed(message: SecretsClosed().localizedDescription)
            return state
        }
    }

    /// All of them, two with a tool that no longer asks.
    static var allowing: [ConnectionState] {
        all.map { state in
            var state = state
            if state.id == notion.id { state.config.policies["notion-create-comment"] = .allow }
            if state.id == files.id { state.config.policies["write_file"] = .allow }
            return state
        }
    }

    /// As it is in the documentation of a program, with a key to fill in.
    static let configuration = """
        {"mcpServers": {
          "Filesystem": {"command": "npx", "args": ["-y", "@modelcontextprotocol/server-filesystem", "/Users/ana/Projetos"]},
          "Postgres": {"command": "uvx", "args": ["postgres-mcp", "--access-mode=restricted"], "env": {"DATABASE_URI": "postgres://ana@localhost/loja"}},
          "Sentry": {"url": "https://mcp.sentry.dev/mcp"}
        }}
        """

    static func uuid(_ number: Int) -> UUID {
        UUID(uuidString: "C0000000-0000-4000-8000-" + String(format: "%012d", number)) ?? UUID()
    }

    private static func state(
        _ service: String, id number: Int, status: ConnectionStatus? = nil, tools: [(String, String, String, ToolAccess)] = []
    ) -> ConnectionState {
        let entry = SampleCatalog.entry(service)
        let id = uuid(number)
        return ConnectionState(
            config: ConnectionConfig(id: id, name: entry.name, catalogID: entry.id, transport: entry.transport, auth: entry.auth),
            status: status ?? .connected(toolCount: tools.count),
            tools: tools.map { tool($0.0, $0.1, $0.2, $0.3, id, service) }
        )
    }

    static func tool(
        _ name: String, _ title: String, _ description: String, _ access: ToolAccess, _ connection: UUID, _ service: String
    ) -> ToolDescriptor {
        ToolDescriptor(
            name: "\(service)_\(name)", title: title, description: description, inputSchema: ["type": "object"], access: access,
            origin: .connection(id: connection, toolName: name)
        )
    }
}
