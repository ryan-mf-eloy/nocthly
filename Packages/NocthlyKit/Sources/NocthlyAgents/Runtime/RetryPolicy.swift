import Foundation
import NocthlyCore

/// How temporary provider errors are retried. Only used while nothing of the answer was shown.
public struct RetryPolicy: Sendable {
    var retries: Int
    var firstDelay: TimeInterval
    /// A provider asking for a longer wait than this gets its error shown instead.
    var longestDelay: TimeInterval
    var sleep: @Sendable (Duration) async throws -> Void

    public init(
        retries: Int = 3, firstDelay: TimeInterval = 1, longestDelay: TimeInterval = 30,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.retries = retries
        self.firstDelay = firstDelay
        self.longestDelay = longestDelay
        self.sleep = sleep
    }

    /// Runs `body` again after temporary errors. `body` calls its argument as soon as something was shown.
    func run<Value>(_ body: (_ didShow: () -> Void) async throws -> Value) async throws -> Value {
        var attempt = 0
        while true {
            var hasShown = false
            do {
                return try await body { hasShown = true }
            } catch let error as AgentError where error.isTransient && !hasShown && attempt < retries {
                guard let delay = delay(after: error, attempt: attempt) else { throw error }
                try await sleep(.seconds(delay))
                attempt += 1
            }
        }
    }

    /// 1, 3 and 9 seconds with some jitter, or what the provider asked for.
    func delay(after error: AgentError, attempt: Int) -> TimeInterval? {
        let growing = firstDelay * pow(3, Double(attempt)) * Double.random(in: 0.8...1.2)
        guard case .rateLimited(let wait?) = error else { return growing }
        return wait > longestDelay ? nil : max(wait, growing)
    }
}
