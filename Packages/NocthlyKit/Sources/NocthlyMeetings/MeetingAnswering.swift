import Foundation
import NocthlyCore

/// Answers through the assistant: a read-only turn whose conversation is thrown away.
public enum MeetingAnswering {
    /// - Parameter conversations: where the assistant keeps the turn while it runs. Not the person's history.
    public static func answer(
        _ request: MeetingAnswerRequest, with assistant: any AssistantService,
        in conversations: any ConversationsRepository, onPartial: @Sendable (String) -> Void
    ) async throws -> MeetingAnswer {
        // A title of its own keeps the runtime from asking a model for one.
        let conversation = Conversation(title: "meeting")
        try await conversations.save(conversation)
        let result: Result<MeetingAnswer, any Error>
        do {
            result = .success(try await collect(request, with: assistant, in: conversation.id, onPartial: onPartial))
        } catch {
            result = .failure(error)
        }
        // In a task of its own: a cancelled answer must not stay behind either.
        await Task { try? await conversations.delete(id: conversation.id) }.value
        try Task.checkCancellation()
        return try result.get()
    }

    private static func collect(
        _ request: MeetingAnswerRequest, with assistant: any AssistantService, in conversation: UUID,
        onPartial: (String) -> Void
    ) async throws -> MeetingAnswer {
        let context = AssistantContext(notes: request.context, images: request.images, purpose: .meetingAnswer, projectID: request.projectID)
        var text = "", sources: [String] = [], tools: [String: ToolDescriptor] = [:]
        for try await update in assistant.send(request.prompt, in: conversation, context: context) {
            switch update {
            case .message(let message) where message.role == .assistant:
                // What comes before a tool call is thinking aloud. The last message is the answer.
                guard !message.text.isEmpty else { continue }
                text = message.text
                onPartial(text)
            case .toolStarted(let call, let tool):
                tools[call.id] = tool
            case .toolFinished(let result, let widget):
                guard !result.isError, let source = source(of: tools[result.callID], widget: widget) else { continue }
                if !sources.contains(source) { sources.append(source) }
            default:
                break
            }
        }
        return MeetingAnswer(text: text, sources: Array(sources.prefix(4)))
    }

    private static func source(of tool: ToolDescriptor?, widget: WidgetModel?) -> String? {
        guard let tool, tool.name != "find_tools" else { return nil }
        guard let widget else { return tool.title }
        return widget.title.isEmpty || widget.title == widget.serviceName
            ? widget.serviceName : "\(widget.serviceName): \(widget.title)"
    }
}
