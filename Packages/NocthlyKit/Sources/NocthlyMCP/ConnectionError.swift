import Foundation
import NocthlyCore

/// What goes wrong around a connection, in words for the person.
public enum ConnectionError: LocalizedError, Hashable, Sendable {
    case unknownConnection
    case invalidName
    case invalidAddress
    /// A secret would travel unencrypted to a machine outside the local network.
    case insecureAddress
    case missingCommand
    case commandNotFound(String)
    /// The program is there, but the system would not start it.
    case launchFailed(String)
    case processFailed(String)
    case missingSecret
    case missingClientID
    case signInRequired
    case signInTimedOut
    case signInRefused(String?)
    /// The person signed in to an account that another connection has.
    case accountInUse(String)
    case certificateNotTrusted
    case certificateUnavailable
    case notConnected(String)
    case toolUnavailable(String)
    case toolBlocked(String)
    case invalidArguments

    public var errorDescription: String? {
        switch self {
        case .unknownConnection: L("Esta conexão não existe mais.", "This connection no longer exists.")
        case .invalidName: L("Dê um nome à conexão.", "Give the connection a name.")
        case .invalidAddress:
            L("O endereço precisa começar com https:// e ter um servidor.", "The address must start with https:// and name a server.")
        case .insecureAddress:
            L("Este endereço não é seguro para enviar a chave. Use https://.",
              "This address is not safe for sending the key. Use https://.")
        case .missingCommand: L("Informe o comando do servidor.", "Enter the server's command.")
        case .commandNotFound(let command):
            L("Não encontrei o comando \"\(command)\" neste Mac.", "The command \"\(command)\" was not found on this Mac.")
        case .launchFailed(let command):
            L("Não foi possível iniciar o comando \"\(command)\".", "The command \"\(command)\" could not be started.")
        case .processFailed(let detail):
            detail.isEmpty
                ? L("O servidor encerrou.", "The server exited.")
                : L("O servidor encerrou: \(detail)", "The server exited: \(detail)")
        case .missingSecret: L("Falta a chave desta conexão.", "This connection's key is missing.")
        case .missingClientID: L("Falta o ID do cliente OAuth.", "The OAuth client ID is missing.")
        case .signInRequired: L("Entre de novo para continuar.", "Sign in again to continue.")
        case .signInTimedOut: L("O login não foi concluído a tempo.", "The sign-in was not finished in time.")
        case .signInRefused(let reason):
            reason.map { L("O login foi recusado: \($0)", "The sign-in was refused: \($0)") }
                ?? L("O login foi recusado.", "The sign-in was refused.")
        case .accountInUse(let account):
            L("\(account) já está conectada. Entre com outra conta.", "\(account) is already connected. Sign in with another account.")
        case .certificateNotTrusted:
            L("O certificado deste servidor local não foi confirmado.", "This local server's certificate was not confirmed.")
        case .certificateUnavailable:
            L("Não foi possível ler o certificado do servidor local.", "The local server's certificate could not be read.")
        case .notConnected(let name): L("\(name) não está conectado.", "\(name) is not connected.")
        case .toolUnavailable(let name):
            L("A ferramenta \(name) não está disponível.", "The tool \(name) is not available.")
        case .toolBlocked(let name): L("A ferramenta \(name) está bloqueada.", "The tool \(name) is blocked.")
        case .invalidArguments: L("Os argumentos precisam ser um objeto JSON.", "The arguments must be a JSON object.")
        }
    }
}
