import Foundation

/// What the person reads when a request to a model fails.
extension AgentError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .missingKey(let backend):
            L("Falta a chave \(Self.owner(of: backend)). Adicione nos Ajustes.", "The \(backend.displayName) key is missing. Add it in Settings.")
        case .unauthorized(let backend):
            backend.usesSubscription
                ? L("Entre de novo em \(backend.displayName).", "Sign in to \(backend.displayName) again.")
                : L("A chave \(Self.owner(of: backend)) não foi aceita. Confira nos Ajustes.", "The \(backend.displayName) key was not accepted. Check it in Settings.")
        // Subscriptions can ask for hours. Whatever does not look like a wait comes from a broken header.
        case .rateLimited(let wait?) where (1..<8 * 86_400).contains(wait):
            L("Limite de uso atingido. Tente de novo em \(Self.text(for: wait)).", "Usage limit reached. Try again in \(Self.text(for: wait)).")
        case .rateLimited:
            L("Limite de uso atingido. Tente de novo daqui a pouco.", "Usage limit reached. Try again in a moment.")
        case .overloaded:
            L("O serviço está sobrecarregado. Tente de novo daqui a pouco.", "The service is overloaded. Try again in a moment.")
        case .network(let message):
            L("Falha na conexão: \(message)", "Connection failed: \(message)")
        case .processFailed(let code, let message):
            message.isEmpty ? L("O agente parou com o código \(code).", "The agent stopped with code \(code).") : message
        case .invalidResponse(let message), .unavailable(let message):
            message
        }
    }

    private static func owner(of backend: BackendID) -> String {
        switch backend {
        case .anthropicAPI: "da API do Claude"
        case .openAIAPI: "da API da OpenAI"
        case .geminiAPI: "da API do Gemini"
        default: "de \(backend.displayName)"
        }
    }

    private static func text(for wait: TimeInterval) -> String {
        switch wait {
        case ..<100: "\(Int(wait.rounded(.up))) s"
        case ..<5_400: "\(Int((wait / 60).rounded(.up))) min"
        default: "\(Int((wait / 3_600).rounded(.up))) h"
        }
    }
}
