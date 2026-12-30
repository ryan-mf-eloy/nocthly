import Foundation
import NocthlyCore

public enum MeetingError: LocalizedError, Hashable, Sendable {
    case noRunningMeeting
    case meetingNotFound
    case nothingToSummarize
    case windowNotFound
    case emptyScreenshot

    public var errorDescription: String? {
        switch self {
        case .noRunningMeeting: L("Nenhuma reunião em andamento.", "No meeting is running.")
        case .meetingNotFound: L("Esta reunião não existe mais.", "This meeting no longer exists.")
        case .nothingToSummarize: L("Esta reunião não tem transcrição para resumir.", "This meeting has no transcript to summarize.")
        case .windowNotFound: L("Não encontrei a janela da reunião.", "Could not find the meeting window.")
        case .emptyScreenshot: L("A captura da reunião veio vazia.", "The meeting screenshot came back empty.")
        }
    }
}

/// Something went wrong without ending the meeting. Kept as a value, so the text follows the interface language.
enum MeetingProblem: Hashable, Sendable {
    /// Text from the transcriber, already localized.
    case transcriber(MeetingWarning)
    case transcriptionStopped
    case noModel
    case modelBusy
    case modelFailed
    case summaryFailed
    case noteFailed
    case storage
    case screen

    var message: String {
        switch self {
        case .transcriber(let warning): warning.message
        case .transcriptionStopped:
            L("A transcrição parou. O que já foi dito está salvo.", "Transcription stopped. What was said so far is saved.")
        case .noModel:
            L("Nenhum modelo de IA disponível. A transcrição continua.", "No AI model is available. Transcription continues.")
        case .modelBusy:
            L("O provedor de IA atingiu o limite. A transcrição continua.", "The AI provider hit its limit. Transcription continues.")
        case .modelFailed:
            L("O modelo de IA não respondeu. A transcrição continua.", "The AI model did not answer. Transcription continues.")
        case .summaryFailed:
            L("Não consegui escrever o resumo. A transcrição está salva; tente de novo na tela da reunião.",
              "Could not write the summary. The transcript is saved; try again from the meeting screen.")
        case .noteFailed:
            L("O resumo está pronto, mas não consegui criar a nota.", "The summary is ready, but the note could not be created.")
        case .storage:
            L("Não consegui salvar a reunião no disco. Vou tentar de novo.", "Could not save the meeting to disk. Trying again.")
        case .screen:
            L("Não consegui capturar a janela da reunião.", "Could not capture the meeting window.")
        }
    }

    var warning: MeetingWarning {
        switch self {
        case .transcriber(let warning): warning
        case .screen: MeetingWarning(message, permission: .screenRecording)
        default: MeetingWarning(message)
        }
    }

    static func model(_ error: any Error) -> MeetingProblem {
        switch error as? AgentError {
        case .missingKey, .unauthorized, .unavailable: .noModel
        case .rateLimited, .overloaded: .modelBusy
        case .network, .invalidResponse, .processFailed, nil: .modelFailed
        }
    }

    static func transcription(_ error: any Error) -> MeetingProblem {
        if let message = (error as? any LocalizedError)?.errorDescription, !message.isEmpty { return .transcriber(MeetingWarning(message)) }
        return .transcriptionStopped
    }
}
