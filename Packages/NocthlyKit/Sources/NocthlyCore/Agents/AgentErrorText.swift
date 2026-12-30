import Foundation

/// What the person reads when a request to a model fails.
extension AgentError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .missingKey(let backend):
            L("Falta a chave de \(backend.displayName). Adicione nos Ajustes.", "The \(backend.displayName) key is missing. Add it in Settings.")
        case .unauthorized(let backend):
            backend.usesSubscription
                ? L("Entre de novo em \(backend.displayName).", "Sign in to \(backend.displayName) again.")
                : L("A chave de \(backend.displayName) não foi aceita. Confira nos Ajustes.", "The \(backend.displayName) key was not accepted. Check it in Settings.")
        case .rateLimited(let wait?) where wait >= 1:
            L("Limite de uso atingido. Tente de novo em \(Int(wait.rounded(.up))) s.", "Usage limit reached. Try again in \(Int(wait.rounded(.up))) s.")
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
}
