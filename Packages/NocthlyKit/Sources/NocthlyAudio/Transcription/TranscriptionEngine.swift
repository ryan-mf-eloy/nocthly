import Foundation
import NocthlyCore

/// FluidAudio has a type of this name too. The module's own wins over both imports.
typealias AudioSource = NocthlyCore.AudioSource

/// Turns the audio of a meeting into text. One engine serves both sources at once.
protocol TranscriptionEngine: Sendable {
    /// Whether it can work without downloading anything.
    var isInstalled: Bool { get async }

    /// Downloads what is missing. Returns at once when nothing is.
    func install(progress: @escaping @Sendable (Double?) -> Void) async throws

    /// Loads what lets it answer quickly from the first word on. Everything works without it, only later. Several can
    /// ask for it at the same time, and the work is done once.
    func prepare() async throws

    /// Transcribes until the chunks end, then delivers the last words.
    /// - Parameters:
    ///   - vocabulary: names and terms to favour, where the engine can.
    ///   - heard: called with the meeting time up to which everything was understood. After a failure, the next call
    ///     gets the audio from there on.
    func transcribe(
        _ chunks: AsyncStream<AudioChunk>, from source: AudioSource, favouring vocabulary: [String],
        heard: @escaping @Sendable (TimeInterval) -> Void, emit: @escaping @Sendable (TranscriptionUpdate) -> Void
    ) async throws

    /// Lets go of what `prepare` loaded and nobody used.
    func release() async
}

extension TranscriptionEngine {
    func release() async {}
}

/// Does something once for everybody who needs it. A failure is forgotten: the next one tries again. Whoever is
/// cancelled while waiting stops it for all.
final class SharedWork: Sendable {
    private let task = MutexBox<Task<Void, any Error>?>(nil)

    func callAsFunction(_ work: @escaping @Sendable () async throws -> Void) async throws {
        let task = self.task.withLock { current in
            let task = current ?? Task { try await work() }
            current = task
            return task
        }
        do {
            try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        } catch {
            self.task.withLock { if $0 == task { $0 = nil } }
            throw error
        }
    }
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
