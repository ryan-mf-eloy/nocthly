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
    /// What the assistant may reach in it. `nil` is everything.
    public var projectID: UUID?
    /// A question went with words that are not the person's and do not show in it, such as those of a meeting or a note. The
    /// answers may repeat them.
    public var hasNotes: Bool

    public init(
        id: UUID = UUID(), title: String = "", createdAt: Date = Date(), updatedAt: Date = Date(),
        model: ModelRef? = nil, backendSessionID: String? = nil, projectID: UUID? = nil, hasNotes: Bool = false
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.model = model
        self.backendSessionID = backendSessionID
        self.projectID = projectID
        self.hasNotes = hasNotes
    }
}

public protocol ConversationsRepository: Sendable {
    /// - Parameter projectID: `nil` for every project.
    func conversations(in projectID: UUID?, limit: Int) async throws -> [Conversation]
    func conversation(id: UUID) async throws -> Conversation?
    /// One that exists keeps its project, so that a copy read before a move does not undo it. Moving is `ProjectsRepository.assign`.
    func save(_ conversation: Conversation) async throws
    func delete(id: UUID) async throws
    func messages(in conversationID: UUID) async throws -> [ChatMessage]
    /// Inserts the message or replaces the one with the same id, keeping its position.
    func save(_ message: ChatMessage, in conversationID: UUID) async throws
    /// Forgets a message and everything after it, so its question can be asked again or rewritten. A command-line
    /// agent's session still remembers them, so the conversation lets go of it too. Unknown ids change nothing.
    func rewind(_ conversationID: UUID, before messageID: UUID) async throws
    func changes() -> AsyncStream<Void>
}

extension ConversationsRepository {
    public func conversations(limit: Int) async throws -> [Conversation] { try await conversations(in: nil, limit: limit) }
}
