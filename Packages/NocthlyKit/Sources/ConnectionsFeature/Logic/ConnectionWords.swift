import Foundation
import NocthlyCore

/// How a connection is described to the person.
nonisolated enum ConnectionWords {
    static func status(_ state: ConnectionState) -> String {
        switch state.status {
        case .disconnected: state.config.isEnabled ? L("Desconectada", "Disconnected") : L("Desligada", "Off")
        case .connecting: L("Conectando…", "Connecting…")
        case .authorizing: L("Esperando seu login no navegador", "Waiting for you to sign in, in the browser")
        case .connected(let count): L("Conectada", "Connected") + " · " + tools(count)
        case .failed(let message): message
        }
    }

    static func tools(_ count: Int) -> String {
        count == 1 ? L("1 ferramenta", "1 tool") : L("\(count) ferramentas", "\(count) tools")
    }

    static func signIn(_ entry: CatalogEntry) -> String {
        switch entry.signIn {
        case .oneClick: L("Um clique", "One click")
        case .ownClient: L("Pede um app seu", "Needs your own app")
        case .token: L("Pede uma chave", "Needs a key")
        }
    }

    /// Where a connection goes: a host, or a program.
    static func destination(_ transport: ConnectionTransport) -> String {
        switch transport {
        case .http(let url): revealed(url.host.map { $0 + (url.port.map { ":\($0)" } ?? "") } ?? url.absoluteString)
        case .stdio: revealed(transport.commandLine ?? "")
        }
    }

    static func policy(_ policy: ToolPolicy) -> String {
        switch policy {
        case .ask: L("Perguntar", "Ask")
        case .allow: L("Permitir", "Allow")
        case .block: L("Bloquear", "Block")
        }
    }

    static func group(_ access: ToolAccess) -> String {
        switch access {
        case .read: L("Só consultam", "Only look things up")
        case .write: L("Fazem mudanças", "Make changes")
        case .destructive: L("Podem apagar", "Can delete")
        }
    }

    /// A server that is not at a known address of the catalogue has no one to vouch for it.
    static func explanation(isKnownService: Bool) -> String {
        isKnownService
            ? L("Os grupos seguem o que o serviço diz de cada ferramenta. O Nocthly não tem como conferir. As que podem apagar sempre perguntam.",
                "The groups follow what the service says about each tool. Nocthly has no way to check it. The ones that can delete always ask.")
            : L("Este servidor não está no catálogo, então tudo começa perguntando. Os grupos seguem o que ele diz de si, e o Nocthly não tem como conferir.",
                "This server is not in the catalogue, so everything starts by asking. The groups follow what it says about itself, and Nocthly has no way to check it.")
    }

    /// What signing out means depends on how the connection signs in. `nil` when there is nothing to forget.
    static func signOut(_ auth: ConnectionAuth) -> String? {
        switch auth {
        case .none: nil
        case .oauth, .oauthClient: L("Sair da conta", "Sign out")
        case .header: L("Esquecer a chave", "Forget the key")
        }
    }
}
