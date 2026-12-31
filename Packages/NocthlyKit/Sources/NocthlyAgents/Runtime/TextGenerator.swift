import Foundation
import NocthlyCore

/// One-shot generation without tools, for summaries, answers and titles.
public struct TextGenerator: TextGenerating {
    private let router: ModelRouter
    private let retry: RetryPolicy

    public init(router: ModelRouter, retry: RetryPolicy = RetryPolicy()) {
        self.router = router
        self.retry = retry
    }

    public func generate(system: String, prompt: String, images: [ImageAttachment], purpose: ModelPurpose) async throws -> String {
        let choice = try await router.choose(for: purpose, needsImages: !images.isEmpty, length: system.count + prompt.count)
        return try await write(system: system, prompt: prompt, images: images, with: choice, purpose: purpose)
    }

    public func streamText(
        system: String, prompt: String, images: [ImageAttachment], purpose: ModelPurpose
    ) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let choice = try await router.choose(for: purpose, needsImages: !images.isEmpty, length: system.count + prompt.count)
                    _ = try await write(system: system, prompt: prompt, images: images, with: choice, purpose: purpose) {
                        continuation.yield($0)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Returns the whole text. An answer cut by the length limit is returned as far as it got. Without `progress`
    /// nobody saw the text, so an answer that broke off halfway is tried again too.
    func write(
        system: String, prompt: String, images: [ImageAttachment], with choice: ModelRouter.Choice, purpose: ModelPurpose,
        progress: ((String) -> Void)? = nil
    ) async throws -> String {
        // The limit includes the model's reasoning, so it is much larger than the text expected.
        let request = AgentRequest(
            model: choice.model.model, system: system, messages: [.user(prompt, images: images.map(ImageFitting.fit))],
            maxOutputTokens: purpose == .quick ? 4096 : 16_000, effort: choice.effort, keepsSession: false
        )
        return try await retry.run { didShow in
            var text = ""
            var stop: StopReason?
            for try await event in choice.backend.stream(request) {
                switch event {
                case .textDelta(let delta):
                    text += delta
                    guard let progress else { break }
                    didShow()
                    progress(text)
                case .completed(let reason):
                    stop = reason
                default:
                    break
                }
            }
            try Task.checkCancellation()
            if stop == .refusal {
                throw AgentError.unavailable(L("O modelo recusou este pedido.", "The model declined this request."))
            }
            guard stop != nil else { throw AgentError.interrupted }
            guard text.contains(where: { !$0.isWhitespace }) else {
                throw AgentError.invalidResponse(L("O modelo não escreveu nada.", "The model wrote nothing."))
            }
            return text
        }
    }
}
