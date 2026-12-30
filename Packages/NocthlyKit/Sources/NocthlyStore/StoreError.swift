import Foundation
import NocthlyCore

public enum StoreError: Error, Hashable, Sendable {
    /// The file was written by a later version of the app.
    case newerVersion
    case conversationNotFound
    case meetingNotFound
    case unsupportedImage(mimeType: String)
    case mirrorFolderUnavailable(path: String)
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
        case .unsupportedImage(let mimeType):
            L("Formato de imagem não suportado: \(mimeType).", "Unsupported image format: \(mimeType).")
        case .mirrorFolderUnavailable(let path):
            L("A pasta espelho não está disponível: \(path).", "The mirror folder is not available: \(path).")
        }
    }
}
