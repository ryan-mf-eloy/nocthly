import Foundation
import NocthlyCore

/// Prepares saved messages for a model: complete tool exchanges only, and no more text than the budget allows.
enum ConversationHistory {
    /// About 100 thousand tokens. Models take more, but long histories are slow and expensive.
    static let budget = 400_000

    static func prepared(_ messages: [ChatMessage], budget: Int = budget) -> [ChatMessage] {
        shortened(trimmed(completed(messages), budget: budget), budget: budget)
    }

    /// Every call gets exactly one result, right after the message that made it. Providers refuse anything else, and
    /// a cancelled turn can leave calls without results.
    static func completed(_ messages: [ChatMessage]) -> [ChatMessage] {
        var output: [ChatMessage] = []
        var index = 0
        while index < messages.count {
            let message = messages[index]
            index += 1
            guard message.role != .tool else { continue } // Its calls were dropped or never existed.
            output.append(message)
            guard message.role == .assistant, !message.toolCalls.isEmpty else { continue }
            var results: [String: ToolResult] = [:]
            var toolMessage: ChatMessage?
            while index < messages.count, messages[index].role == .tool {
                toolMessage = toolMessage ?? messages[index]
                for case .toolResult(let result) in messages[index].parts { results[result.callID] = result }
                index += 1
            }
            var answer = toolMessage ?? ChatMessage(role: .tool, parts: [], createdAt: message.createdAt)
            answer.parts = message.toolCalls.map {
                .toolResult(results[$0.id] ?? .text("Cancelled before it finished.", callID: $0.id, isError: true))
            }
            output.append(answer)
        }
        return output
    }

    /// Drops whole turns from the start. A turn begins with what the person wrote, so a call never loses its result.
    ///
    /// The cut moves in large steps: as the conversation grows, it stays in the same place for many turns, which keeps
    /// the provider's cache and the model's earlier reasoning usable.
    static func trimmed(_ messages: [ChatMessage], budget: Int) -> [ChatMessage] {
        let costs = messages.map(cost)
        let total = costs.reduce(0, +)
        guard total > budget else { return messages }
        let step = max(budget * 2 / 5, 1)
        let excess = (total - budget + step - 1) / step * step
        let starts = messages.indices.filter { messages[$0].role == .user }
        guard let last = starts.last else { return messages }
        var dropped = 0
        var previous = 0
        for start in starts {
            dropped += costs[previous..<start].reduce(0, +)
            previous = start
            if dropped >= excess { return Array(messages[start...]) }
        }
        return Array(messages[last...])
    }

    /// When one turn alone is over the budget, its oldest tool results go first. The latest ones always stay.
    static func shortened(_ messages: [ChatMessage], budget: Int) -> [ChatMessage] {
        var total = messages.map(cost).reduce(0, +)
        guard total > budget, let latest = messages.lastIndex(where: { $0.role == .tool }) else { return messages }
        var messages = messages
        for index in messages.indices where index < latest && messages[index].role == .tool && total > budget {
            let before = cost(messages[index])
            messages[index].parts = messages[index].parts.map { part in
                guard case .toolResult(let result) = part, cost(part) > 200 else { return part }
                return .toolResult(.text("[Removed to save space. Run the tool again if needed.]", callID: result.callID, isError: result.isError))
            }
            total -= before - cost(messages[index])
        }
        return messages
    }

    private static func cost(_ message: ChatMessage) -> Int { message.parts.map(cost).reduce(0, +) }

    private static func cost(_ part: MessagePart) -> Int {
        switch part {
        case .text(let text): text.count
        case .image(let image): cost(image)
        // What is in it has a budget of its own, in `FileDelivery`.
        case .file(let file): file.mention.count
        case .reference(let reference): ReferenceDelivery.mention(reference).count
        case .reasoning(let text, let signature): text.count + (signature?.count ?? 0) / 4
        case .toolCall(let call): call.arguments.jsonString.count + call.name.count
        case .toolResult(let result):
            result.content.reduce(0) { total, item in
                if case .image(let image) = item { total + cost(image) } else { total + item.plainText.count }
            }
        }
    }

    /// What an image costs in tokens, or more when it is big: a whole budget of them stays near 27 MB once encoded,
    /// which leaves room for whole files and is about as much as is worth sending with every step.
    private static func cost(_ image: ImageAttachment) -> Int { max(6_000, image.data.count / 50) }
}
