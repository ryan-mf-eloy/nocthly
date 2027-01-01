import Foundation
import NocthlyCore

/// Why a connection failed, reduced to what can be done about it.
///
/// The connection manager only gives a sentence for the person, so this reads that sentence. One it does not know is
/// still shown whole on the page of the connection.
nonisolated enum Trouble: Hashable {
    /// The sign-in ran out or was not finished.
    case signIn
    /// The key, or the client, was refused or is gone.
    case key
    /// The server wants a sign-in, and the connection has none.
    case asksForKey
    /// The server does not register apps by itself.
    case needsClient
    /// No internet. Nothing is wrong with the connection.
    case offline
    /// Three words about anything else.
    case other(String)

    init(_ message: String) {
        self = Self.known.first { message.contains($0.0) || message.contains($0.1) }?.2()
            ?? .other(L("não conectou", "did not connect"))
    }

    /// In the order they are looked for. What a program said when it closed can contain any of the others.
    private static let known: [(String, String, @Sendable () -> Trouble)] = [
        ("O servidor encerrou", "The server exited", { .other(L("o programa fechou", "the program quit")) }),
        ("Não encontrei o comando", "was not found on this Mac", { .other(L("comando não encontrado", "command not found")) }),
        ("iniciar o comando", "could not be started", { .other(L("o programa não abriu", "the program did not open")) }),
        ("Sem conexão com a internet", "No internet connection", { .offline }),
        ("As Chaves do Mac estão fechadas", "Keychain is closed", { .other(L("esperando a sua senha", "waiting for your password")) }),
        ("recusou a chave", "refused the key", { .key }),
        ("Falta a chave", "key is missing", { .key }),
        ("Confira o ID e o segredo", "Check the client ID and secret", { .key }),
        ("registro automático", "automatic registration", { .needsClient }),
        ("Falta o ID do cliente", "client ID is missing", { .needsClient }),
        ("pede login", "asks for a sign-in", { .asksForKey }),
        ("não segue o padrão", "does not follow the MCP", { .other(L("login não suportado", "unsupported sign-in")) }),
        ("Entre de novo", "Sign in again", { .signIn }),
        // Another connection has the account this one was signed in to.
        ("Entre com outra conta", "Sign in with another account", { .signIn }),
        ("O login não foi", "The sign-in was", { .signIn }),
        ("O login foi", "The sign-in was", { .signIn }),
        ("não tem acesso", "has no access", { .other(L("conta sem acesso", "no access")) }),
        ("Não há um servidor", "There is no MCP server", { .other(L("nada neste endereço", "nothing there")) }),
        ("para esperar", "asked to wait", { .other(L("ocupado agora", "busy now")) }),
        ("não respondeu", "did not answer", { .other(L("não respondeu", "no answer")) }),
        ("não está aberto", "is not running", { .other(L("app fechado", "app is closed")) }),
        ("não foi encontrado", "was not found", { .other(L("endereço não encontrado", "address not found")) }),
        ("ertificado", "ertificate", { .other(L("certificado recusado", "certificate refused")) }),
    ]
}
