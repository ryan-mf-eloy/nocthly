import Foundation
import NocthlyCore

/// The assistant: runs whole turns, with tools and approvals, on whichever provider the router picks.
public final class AgentRuntime: AssistantService {
    public typealias WidgetBuilder = @Sendable (ToolCall, ToolDescriptor?, ToolResult) async -> WidgetModel?

    struct Dependencies: Sendable {
        var conversations: any ConversationsRepository
        var projects: any ProjectsRepository
        var updates: ConversationUpdates
        var router: ModelRouter
        var tools: ToolHub
        var bridge: BridgeListener?
        var settings: @Sendable () -> AppSettings
        var widget: WidgetBuilder
        var deeds: @Sendable (UUID) async -> [WidgetDeed]
        var retry: RetryPolicy
        var now: @Sendable () -> Date
        /// Context notes of earlier turns, by message. Sending them again unchanged keeps the provider's cache valid.
        var pastNotes = MutexBox<[UUID: String]>([:])
        /// Conversations that got notes of the app, whose words are not only those of the person.
        var withNotes = MutexBox<Set<UUID>>([])
        var personal = PersonalSources()
        /// The first words that stand for a title until an answer brings a better one, by conversation.
        var provisionalTitles = MutexBox<[UUID: String]>([:])
        var files: (any FileReading)?
        var attachments: (any AttachmentsRepository)?
        /// Files a service said no to, which go to it as text from then on.
        var refusedFiles = MutexBox<[BackendID: Set<UUID>]>([:])
    }

    private struct Running { var token: UUID, task: Task<Void, Never> }

    private let dependencies: Dependencies
    private let running = MutexBox<[UUID: Running]>([:])

    /// - Parameters:
    ///   - bridge: how command-line backends reach the tools. While it cannot listen they answer without any.
    ///   - files: with `attachments`, opens the files of the questions. Without them a model only gets their names.
    ///   - personal: what every answer takes into account about the person.
    ///   - widget: draws a tool result natively. `nil` results show as plain text.
    ///   - deeds: what the person did on the widgets of a conversation, which the model is told.
    public init(
        conversations: any ConversationsRepository, projects: any ProjectsRepository, router: ModelRouter, tools: ToolHub, bridge: BridgeListener? = nil,
        files: (any FileReading)? = nil, attachments: (any AttachmentsRepository)? = nil, personal: PersonalSources = PersonalSources(),
        settings: @escaping @Sendable () -> AppSettings, widget: @escaping WidgetBuilder,
        deeds: @escaping @Sendable (UUID) async -> [WidgetDeed] = { _ in [] }, retry: RetryPolicy = RetryPolicy(), now: @escaping @Sendable () -> Date = { Date() }
    ) {
        dependencies = Dependencies(
            conversations: conversations, projects: projects, updates: ConversationUpdates(repository: conversations), router: router, tools: tools,
            bridge: bridge, settings: settings, widget: widget, deeds: deeds, retry: retry, now: now, personal: personal, files: files, attachments: attachments
        )
    }

    /// Turns of one conversation run one after the other. Ending the iteration early cancels the turn and keeps
    /// what was written.
    public func send(
        _ text: String, in conversationID: UUID, context: AssistantContext
    ) -> AsyncThrowingStream<AssistantUpdate, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: AssistantUpdate.self, throwing: (any Error).self)
        let token = UUID()
        let task = running.withLock { running in
            let previous = running[conversationID]?.task
            let task = Task { [dependencies, weak self] in
                await previous?.value
                do {
                    try Task.checkCancellation()
                    let turn = AssistantTurn(dependencies, conversationID: conversationID) { continuation.yield($0) }
                    try await turn.run(text, context: context)
                    continuation.finish()
                } catch is CancellationError {
                    continuation.yield(.finished(.cancelled))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
                self?.running.withLock { if $0[conversationID]?.token == token { $0[conversationID] = nil } }
            }
            running[conversationID] = Running(token: token, task: task)
            return task
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    /// Stops the answers being written and waits until what there is of them is kept. For when the app quits.
    public func shutdown() async {
        let tasks = running.withLock { $0.values.map(\.task) }
        for task in tasks { task.cancel() }
        for task in tasks { await task.value }
    }
}

/// Changes to a conversation, one at a time, so a title written in the background never undoes another change.
actor ConversationUpdates {
    private let repository: any ConversationsRepository
    private var last: Task<Void, any Error>?

    init(repository: any ConversationsRepository) { self.repository = repository }

    /// Finishes even when the calling task is cancelled. Does nothing when the conversation was deleted.
    func update(_ id: UUID, _ change: @escaping @Sendable (inout Conversation) -> Void) async throws {
        let previous = last
        let task = Task { [repository] in
            _ = await previous?.result
            guard var conversation = try await repository.conversation(id: id) else { return }
            let before = conversation
            change(&conversation)
            if conversation != before { try await repository.save(conversation) }
        }
        last = task
        try await task.value
    }
}
