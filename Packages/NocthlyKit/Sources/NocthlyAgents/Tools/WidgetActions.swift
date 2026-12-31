import Foundation
import NocthlyCore

/// Carries out what the person confirms on the widgets of a conversation, by the same way as the tools a model asks for, and
/// keeps what was done with the conversation.
public final class WidgetActions: WidgetActing {
    /// The action with what its question brought.
    public typealias Completing = @Sendable (WidgetAction, ToolResult) throws -> WidgetAction
    /// The thing afterwards, when the service told. Throws when it did not do it.
    public typealias Reading = @Sendable (WidgetAction, ToolResult) throws -> WidgetModel?

    private let tools: ToolHub
    private let connections: any ConnectionManaging
    private let conversations: any ConversationsRepository
    private let projects: any ProjectsRepository
    private let kept: any WidgetDeedsRepository
    private let complete: Completing
    private let read: Reading
    private let now: @Sendable () -> Date

    public init(
        tools: ToolHub, connections: any ConnectionManaging, conversations: any ConversationsRepository, projects: any ProjectsRepository,
        deeds: any WidgetDeedsRepository, complete: @escaping Completing, read: @escaping Reading, now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.tools = tools
        self.connections = connections
        self.conversations = conversations
        self.projects = projects
        kept = deeds
        self.complete = complete
        self.read = read
        self.now = now
    }

    public func prepare(_ action: WidgetAction, in conversationID: UUID?) async throws -> WidgetAction {
        guard let question = action.question else { return action }
        let result = try await run(question.tool, question.arguments, of: action, in: conversationID, isReadOnly: true)
        return try complete(action, result)
    }

    public func perform(_ action: WidgetAction, input: String?, in conversationID: UUID?) async throws -> WidgetDeed {
        // Its arguments still lack what the question brings.
        guard action.question == nil else { throw WidgetActionError.unknown }
        var done = action
        done.arguments = action.arguments(with: input)
        let result = try await run(action.tool, done.arguments, of: action, in: conversationID, isReadOnly: false)
        let widget = try read(done, result)

        var said = input
        if case .choice(_, let options)? = action.input { said = options.first { $0.id == input }?.title ?? input }
        done.input = nil
        let config = await connections.currentStates().first { $0.id == action.connectionID }?.config
        var row = widget?.row(of: action.thing), event = widget?.event(of: action.thing)
        row?.actions = nil
        event?.actions = nil
        let deed = WidgetDeed(date: now(), action: done, said: said, service: config?.name ?? "", account: config?.account, row: row, event: event)
        // It is done, whether or not this can be kept.
        if let conversationID { try? await kept.save(deed, in: conversationID) }
        return deed
    }

    public func deeds(in conversationID: UUID) async -> [WidgetDeed] { (try? await kept.deeds(in: conversationID)) ?? [] }

    private func run(
        _ tool: String, _ arguments: JSONValue, of action: WidgetAction, in conversationID: UUID?, isReadOnly: Bool
    ) async throws -> ToolResult {
        guard await isSameAccount(action) else { throw WidgetActionError.unavailable }
        let scope = ToolScope(conversationID: conversationID, isReadOnly: isReadOnly, project: try await project(of: conversationID))
        return try await tools.perform(tool, of: action.connectionID, with: arguments, in: scope) { [self] tool in
            // An approval takes its time, and the account or the project can change meanwhile.
            guard await isSameAccount(action) else { return false }
            do { return try await project(of: conversationID)?.allows(tool) ?? true } catch { return false }
        }
    }

    private func isSameAccount(_ action: WidgetAction) async -> Bool {
        await connections.currentStates().contains { $0.id == action.connectionID && $0.config.toolKey == action.toolKey }
    }

    /// `nil` when nothing limits the conversation.
    private func project(of conversationID: UUID?) async throws -> ToolProject? {
        guard let conversationID else { return nil }
        // Deleted since: nothing is in either of them any more.
        guard let conversation = try await conversations.conversation(id: conversationID) else { return .nothing }
        guard let id = conversation.projectID else { return nil }
        return try await projects.project(id: id).map(ToolProject.init) ?? .nothing
    }
}

extension WidgetDeed {
    /// What a model is told about it: a record, not a request.
    fileprivate var line: String {
        let place = [service, account].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: ", ")
        let arguments = action.arguments.jsonString
        return "\(SystemPrompt.timestamp(date)) \(action.kind.rawValue) \(action.name ?? "") (\(place)): \(action.tool) \(arguments.prefix(600))"
    }

    /// Goes with the next message the person writes, since the results in the conversation show things as they were.
    static func note(_ deeds: [WidgetDeed]) -> String {
        guard !deeds.isEmpty else { return "" }
        let lines = deeds.suffix(20).map(\.line).joined(separator: "\n")
        return "The person did this themselves, on the cards of this conversation, since their last message. It is done: never do it again.\n"
            + UntrustedText.wrap(lines, source: "actions of the person")
    }
}
