#if canImport(FoundationModels)
import Foundation
import FoundationModels
import NocthlyCore

/// Apple's on-device model. Text only, no tools, and nothing leaves the Mac.
public struct AppleOnDeviceBackend: AgentBackend {
    public let id = BackendID.appleOnDevice
    public let runsToolLoop = false

    public init() {}

    public func availability() async -> BackendAvailability {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .ready(detail: nil)
        case .unavailable(.deviceNotEligible):
            return .unavailable(reason: L("Este Mac não tem suporte ao Apple Intelligence.", "This Mac does not support Apple Intelligence."))
        case .unavailable(.appleIntelligenceNotEnabled):
            return .unavailable(reason: L(
                "Ative o Apple Intelligence nos Ajustes do Sistema.", "Turn on Apple Intelligence in System Settings."
            ))
        case .unavailable(.modelNotReady):
            return .unavailable(reason: L(
                "O macOS ainda está baixando o modelo. Tente mais tarde.", "macOS is still downloading the model. Try again later."
            ))
        case .unavailable:
            return .unavailable(reason: L("O modelo da Apple não está disponível agora.", "Apple's model is not available right now."))
        }
    }

    public func models() async throws -> [ModelInfo] {
        [ModelInfo(
            ref: ModelRef(backend: .appleOnDevice, model: ""), name: L("Modelo da Apple", "Apple model"),
            detail: L("roda neste Mac", "runs on this Mac"), supportsImages: false
        )]
    }

    public func stream(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, any Error> {
        .agentEvents { emit in
            let state = await availability()
            if case .unavailable(let reason) = state { throw AgentError.unavailable(reason) }
            let text = OnDevicePrompt(request)
            let session = LanguageModelSession(instructions: text.instructions)
            let options = GenerationOptions(maximumResponseTokens: min(request.maxOutputTokens, 1200))
            do {
                var written = ""
                for try await snapshot in session.streamResponse(to: text.prompt, options: options) {
                    // Each snapshot holds the whole text so far.
                    let content = snapshot.content
                    guard content.count > written.count else { continue }
                    emit(.textDelta(String(content.dropFirst(written.count))))
                    written = content
                }
                try Task.checkCancellation()
                emit(.completed(.endTurn))
            } catch let error as LanguageModelSession.GenerationError {
                if let error = Self.failure(error) { throw error }
                emit(.completed(.refusal))
            }
        }
    }

    /// `nil` when the model declined to answer.
    private static func failure(_ error: LanguageModelSession.GenerationError) -> AgentError? {
        switch error {
        case .guardrailViolation, .refusal:
            return nil
        case .exceededContextWindowSize:
            return .invalidResponse(L("O texto é longo demais para o modelo local.", "The text is too long for the on-device model."))
        case .assetsUnavailable:
            return .unavailable(L("O modelo da Apple não está disponível agora.", "Apple's model is not available right now."))
        case .unsupportedLanguageOrLocale:
            return .unavailable(L("O modelo da Apple não atende este idioma.", "Apple's model does not support this language."))
        case .rateLimited:
            return .rateLimited(retryAfter: nil)
        case .concurrentRequests:
            return .overloaded
        case .decodingFailure, .unsupportedGuide:
            return .invalidResponse(error.localizedDescription)
        @unknown default:
            return .invalidResponse(error.localizedDescription)
        }
    }
}
#endif
