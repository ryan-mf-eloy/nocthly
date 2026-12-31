import Foundation
import NocthlyCore

public enum CaptureError: Error, Hashable, Sendable {
    case screenPermissionDenied
    case microphonePermissionDenied
    case windowUnavailable
    case displayUnavailable
    case emptyRegion
    case alreadyRecording
    case notRecording
    /// The recording ended before a single frame reached the file.
    case emptyRecording
    case captureFailed(String)
    case unreadableImage
    case imageEncodingFailed
    case unreadableVideo
    case invalidTrimRange
    case folderUnavailable(path: String)
    case saveFailed(String)
}

extension CaptureError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .screenPermissionDenied:
            L("O macOS não liberou a Gravação de Tela para o Nocthly.", "macOS has not allowed Screen Recording for Nocthly.")
        case .microphonePermissionDenied:
            L("O Nocthly não pode usar o microfone. Permita nos Ajustes do Sistema ou grave sem ele.",
              "The microphone is not allowed. Allow it in System Settings or record without it.")
        case .windowUnavailable:
            L("Essa janela não está mais aberta.", "That window is no longer open.")
        case .displayUnavailable:
            L("Essa tela não está mais conectada.", "That display is no longer connected.")
        case .emptyRegion:
            L("A área escolhida é pequena demais.", "The chosen area is too small.")
        case .alreadyRecording:
            L("Já existe uma gravação em andamento.", "A recording is already in progress.")
        case .notRecording:
            L("Nenhuma gravação em andamento.", "Nothing is being recorded.")
        case .emptyRecording:
            L("A gravação terminou antes do primeiro quadro.", "The recording ended before its first frame.")
        case .captureFailed(let detail):
            L("Não foi possível capturar a tela: \(detail)", "Could not capture the screen: \(detail)")
        case .unreadableImage:
            L("Não foi possível ler esta imagem.", "This image could not be read.")
        case .imageEncodingFailed:
            L("Não foi possível gerar a imagem neste formato.", "The image could not be created in this format.")
        case .unreadableVideo:
            L("Não foi possível ler este vídeo.", "This video could not be read.")
        case .invalidTrimRange:
            L("O trecho escolhido é curto demais.", "The chosen range is too short.")
        case .folderUnavailable(let path):
            L("Não foi possível usar a pasta \(path).", "The folder \(path) cannot be used.")
        case .saveFailed(let detail):
            L("Não foi possível salvar a captura: \(detail)", "Could not save the capture: \(detail)")
        }
    }
}
