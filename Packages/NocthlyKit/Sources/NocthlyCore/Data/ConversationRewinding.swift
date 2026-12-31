import Foundation

/// A repository that can drop the end of a conversation in one step.
public protocol ConversationRewinding: ConversationsRepository {
    /// Removes the message and everything after it.
    func removeMessages(from messageID: UUID, in conversationID: UUID) async throws
}

extension ConversationsRepository {
    /// Forgets a message and everything after it, so its question can be asked again or rewritten. A command-line
    /// agent's session still remembers them, so the conversation lets go of it too.
    ///
    /// A repository that is not `ConversationRewinding` gets the conversation written again without them.
    public func rewind(_ conversationID: UUID, before messageID: UUID) async throws {
        // On its own: stopping halfway would lose messages that should stay.
        try await Task {
            let all = try await messages(in: conversationID)
            guard var conversation = try await conversation(id: conversationID),
                  let cut = all.firstIndex(where: { $0.id == messageID }) else { return }
            conversation.backendSessionID = nil
            if let direct = self as? any ConversationRewinding {
                try await direct.removeMessages(from: messageID, in: conversationID)
                try await save(conversation)
            } else {
                try await delete(id: conversationID)
                try await save(conversation)
                for message in all[..<cut] { try await save(message, in: conversationID) }
            }
        }.value
    }
}
