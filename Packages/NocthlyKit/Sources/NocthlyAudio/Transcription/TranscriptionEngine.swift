import Foundation
import NocthlyCore

/// FluidAudio has a type of this name too. The module's own wins over both imports.
typealias AudioSource = NocthlyCore.AudioSource

/// Turns the audio of a meeting into text. One engine serves both sources at once.
protocol TranscriptionEngine: Sendable {
    /// Downloads and loads what is missing.
    func prepare(progress: @escaping @Sendable (Double?) -> Void) async throws

    /// Transcribes until the chunks end, then delivers the last words. Can be called again with the same chunks after
    /// it failed, and goes on with the audio not yet read.
    func transcribe(
        _ chunks: AsyncStream<AudioChunk>, from source: AudioSource, emit: @escaping @Sendable (TranscriptionUpdate) -> Void
    ) async throws
}

/// Why a meeting cannot be transcribed.
public enum TranscriptionFailure: LocalizedError, Hashable, Sendable {
    case unsupportedLanguage(String)
    /// Nothing can be heard: the microphone and the system audio both failed.
    case noAudio
    case modelUnavailable

    public var errorDescription: String? {
        switch self {
        case .unsupportedLanguage(let identifier):
            L("A transcrição da Apple não entende \(name(of: identifier)). Escolha outro idioma ou o motor multilíngue.",
              "Apple's transcription does not support \(name(of: identifier)). Choose another language or the multilingual engine.")
        case .noAudio:
            L("Não foi possível ouvir o microfone nem o áudio do sistema. Confira as permissões do Nocthly em Ajustes do Sistema > Privacidade e Segurança.",
              "Neither the microphone nor the system audio could be heard. Check Nocthly's permissions in System Settings > Privacy & Security.")
        case .modelUnavailable:
            L("Não foi possível baixar o modelo de transcrição. Confira a conexão e o espaço em disco.",
              "The transcription model could not be downloaded. Check the connection and the free disk space.")
        }
    }

    private func name(of identifier: String) -> String {
        AppLanguage.current.locale.localizedString(forIdentifier: identifier) ?? identifier
    }
}
