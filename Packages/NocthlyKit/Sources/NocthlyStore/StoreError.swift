import Foundation
import GRDB
import NocthlyCore

public enum StoreError: Error, Hashable, Sendable {
    /// The file was written by a later version of the app.
    case newerVersion
    case conversationNotFound
    case meetingNotFound
    case projectNotFound
    case unsupportedImage(mimeType: String)
    case mirrorFolderUnavailable(path: String)
    case diskFull
    /// Another program holds the data file.
    case busy
    case damaged
    /// The disk or its permissions do not allow it.
    case inaccessible
    /// Anything else SQLite says, by its number.
    case database(code: Int)

    /// SQLite's own words, with the statement that failed, are for developers.
    init(_ error: DatabaseError) {
        self = switch error.resultCode {
        case .SQLITE_FULL: .diskFull
        case .SQLITE_BUSY, .SQLITE_LOCKED: .busy
        case .SQLITE_CORRUPT, .SQLITE_NOTADB: .damaged
        case .SQLITE_IOERR, .SQLITE_CANTOPEN, .SQLITE_READONLY, .SQLITE_PERM: .inaccessible
        default: .database(code: Int(error.extendedResultCode.rawValue))
        }
    }
}

extension StoreError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .newerVersion:
            L("Seus dados foram salvos por uma versão mais nova do Nocthly. Atualize o app para abri-los.",
              "Your data was saved by a newer version of Nocthly. Update the app to open it.")
        case .conversationNotFound:
            L("Esta conversa foi apagada.", "This conversation was deleted.")
        case .meetingNotFound:
            L("Esta reunião foi apagada.", "This meeting was deleted.")
        case .projectNotFound:
            L("Este projeto foi apagado.", "This project was deleted.")
        case .unsupportedImage(let mimeType):
            L("Formato de imagem não suportado: \(mimeType).", "Unsupported image format: \(mimeType).")
        case .mirrorFolderUnavailable(let path):
            L("A pasta espelho não está disponível: \(path).", "The mirror folder is not available: \(path).")
        case .diskFull:
            L("O disco está cheio.", "The disk is full.")
        case .busy:
            L("Outro programa está usando o arquivo de dados.", "Another program is using the data file.")
        case .damaged:
            L("O arquivo de dados está danificado.", "The data file is damaged.")
        case .inaccessible:
            L("O Mac não deixou ler ou gravar o arquivo de dados.", "The Mac did not allow reading or writing the data file.")
        case .database(let code):
            L("O arquivo de dados deu um erro (código \(code)).", "The data file returned an error (code \(code)).")
        }
    }
}
