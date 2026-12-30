import Foundation

public struct Conversation: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var createdAt: Date
    public var updatedAt: Date
    /// Overrides the default assistant model for this conversation.
    public var model: ModelRef?
    /// Session of a command-line backend.
    public var backendSessionID: String?

    public init(
        id: UUID = UUID(), title: String = "", createdAt: Date = Date(), updatedAt: Date = Date(),
        model: ModelRef? = nil, backendSessionID: String? = nil
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.model = model
        self.backendSessionID = backendSessionID
    }
}

public protocol ConversationsRepository: Sendable {
    func conversations(limit: Int) async throws -> [Conversation]
    func conversation(id: UUID) async throws -> Conversation?
    func save(_ conversation: Conversation) async throws
    func delete(id: UUID) async throws
    func messages(in conversationID: UUID) async throws -> [ChatMessage]
    /// Inserts the message or replaces the one with the same id, keeping its position.
    func save(_ message: ChatMessage, in conversationID: UUID) async throws
    func changes() -> AsyncStream<Void>
}
