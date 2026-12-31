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
        state("github", id: 3, status: .failed(message: L(
            "O GitHub recusou o token. Ele pode ter vencido.", "GitHub refused the token. It may have expired."
        )))
    }

    static var linear: ConnectionState { state("linear", id: 4, status: .authorizing) }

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

    static var all: [ConnectionState] { [notion, granola, linear, github, files, slack] }

    /// All of them, two with a tool that no longer asks.
    static var allowing: [ConnectionState] {
        all.map { state in
            var state = state
            if state.id == notion.id { state.config.policies["notion-create-comment"] = .allow }
            if state.id == files.id { state.config.policies["write_file"] = .allow }
            return state
        }
    }

    private static let sentry = URL(string: "https://mcp.sentry.dev/mcp")!

    static var found: ConnectionImport {
        ConnectionImport(connections: [
            NewConnection(config: ConnectionConfig(
                id: uuid(20), name: "Filesystem",
                transport: .stdio(command: "npx", arguments: ["-y", "@modelcontextprotocol/server-filesystem", "/Users/ana/Projetos"], environment: [:])
            )),
            NewConnection(config: ConnectionConfig(
                id: uuid(21), name: "Postgres",
                transport: .stdio(
                    command: "uvx", arguments: ["postgres-mcp", "--access-mode=restricted"], environment: ["DATABASE_URI": "postgres://…"]
                )
            )),
            NewConnection(config: ConnectionConfig(
                id: uuid(22), name: "Sentry", transport: .http(url: sentry), auth: .oauth
            )),
        ], problems: [L("figma: falta o endereço ou o comando.", "figma: the address or the command is missing.")])
    }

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
