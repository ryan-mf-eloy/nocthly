import Foundation
import NocthlyCore

/// Fits a conversation into the on-device model's small window: about 4 thousand tokens for everything.
struct OnDevicePrompt: Hashable, Sendable {
    /// Characters for the instructions and the prompt together. Leaves room for the answer.
    static let limit = 9_000

    var instructions: String
    var prompt: String

    init(_ request: AgentRequest, limit: Int = Self.limit) {
        instructions = Self.middleCut(request.system, to: limit / 3)
        let left = limit - instructions.count
        let turns = request.messages.compactMap { message -> String? in
            let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return message.role == .assistant ? "Assistant: \(text)" : "Person: \(text)"
        }
        guard turns.count > 1 else {
            let only = request.messages.last { $0.role == .user }?.text ?? ""
            prompt = Self.middleCut(only, to: left)
            return
        }
        // The newest messages matter most, so the oldest are left out first.
        var kept = [Self.middleCut(turns[turns.count - 1], to: left)]
        var used = kept[0].count
        for turn in turns.dropLast().reversed() {
            guard used + turn.count + 2 <= left else { break }
            kept.insert(turn, at: 0)
            used += turn.count + 2
        }
        prompt = kept.joined(separator: "\n\n")
    }

    /// Keeps the start, which has the task, and the end, which has the latest text.
    static func middleCut(_ text: String, to length: Int) -> String {
        guard text.count > length else { return text }
        let mark = "\n[…]\n"
        let half = max((length - mark.count) / 2, 0)
        return text.prefix(half) + mark + text.suffix(half)
    }
}
