import Foundation

public enum DictationUpdate: Hashable, Sendable {
    /// The language is being downloaded. From 0 to 1, when it is known.
    case preparing(progress: Double?)
    /// The microphone is open. What is said from here on is heard.
    case listening
    /// Everything said so far. `settled` does not change any more and `volatile` still may.
    case text(settled: String, volatile: String)
    /// From 0 to 1, at most 15 per second.
    case level(Float)
}

/// Writes in a field what the person says. The sound is not recorded and does not leave this Mac.
public protocol DictationService: Sendable {
    /// Ends when `finish` is called or nobody speaks any more, after a last `.text` with everything settled, and when
    /// whoever reads it goes away. Also when the Mac goes to sleep and when a call begins. Throws a `DictationProblem`,
    /// after that last `.text` too when something was already said.
    /// - Parameters:
    ///   - locale: `nil` follows the settings of the meetings, then the language of the app.
    ///   - vocabulary: names and terms to favour.
    func listen(locale: String?, vocabulary: [String]) -> AsyncThrowingStream<DictationUpdate, any Error>
    /// Closes the microphone at once and lets the last words settle.
    func finish() async
}

public enum DictationProblem: LocalizedError, Hashable, Sendable {
    /// The microphone was not allowed. There is a guide for that.
    case notAllowed
    case noMicrophone
    /// Apple's engine does not know the language.
    case language(String)
    /// It has to be downloaded first, and could not be.
    case noModel
    /// The Mac is already listening to as much as it can.
    case busy
    case stopped

    public var errorDescription: String? {
        switch self {
        case .notAllowed: L("O Nocthly ainda não pode usar o microfone.", "Nocthly may not use the microphone yet.")
        case .noMicrophone: L("Nenhum microfone disponível.", "No microphone available.")
        case .language(let identifier):
            L("Este Mac não transcreve \(name(of: identifier)). Escolha outro idioma em Ajustes, Reuniões.",
              "This Mac does not transcribe \(name(of: identifier)). Choose another language in Settings, Meetings.")
        case .noModel:
            L("O idioma não pôde ser baixado. Confira a conexão e tente de novo.",
              "The language could not be downloaded. Check the connection and try again.")
        case .busy: L("Este Mac já está ouvindo o máximo que consegue.", "This Mac is already listening to all it can.")
        case .stopped: L("A transcrição parou. Tente de novo.", "The transcription stopped. Try again.")
        }
    }

    private func name(of identifier: String) -> String {
        AppLanguage.current.locale.localizedString(forIdentifier: identifier) ?? identifier
    }
}
