import Foundation
import NocthlyCore
import NocthlyMeetings
import Testing

private final class FakeConversations: ConversationsRepository {
    let titles = MutexBox<[UUID: String]>([:])
    func conversations(in projectID: UUID?, limit: Int) -> [Conversation] { [] }
    func conversation(id: UUID) -> Conversation? { nil }
    func save(_ conversation: Conversation) { titles.withLock { $0[conversation.id] = conversation.title } }
    func delete(id: UUID) { titles.withLock { $0[id] = nil } }
    func messages(in conversationID: UUID) -> [ChatMessage] { [] }
    func save(_ message: ChatMessage, in conversationID: UUID) {}
    func rewind(_ conversationID: UUID, before messageID: UUID) {}
    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
}

private struct FakeAssistant: AssistantService {
    var updates: [AssistantUpdate] = []
    var failure: (any Error & Sendable)?
    var waits = false
    let received = MutexBox<AssistantContext?>(nil)

    func send(
        _ text: String, in conversationID: UUID, context: AssistantContext
    ) -> AsyncThrowingStream<AssistantUpdate, any Error> {
        received.withLock { $0 = context }
        return AsyncThrowingStream { continuation in
            for update in updates { continuation.yield(update) }
            if !waits { continuation.finish(throwing: failure) }
        }
    }
}

@Suite struct MeetingAnsweringTests {
    private let request = MeetingAnswerRequest(meetingID: UUID(), prompt: "Qual foi o churn?", context: ["Ana: qual foi o churn?"])
    private let conversations = FakeConversations()

    private func call(_ id: String, _ title: String) -> (ToolCall, ToolDescriptor) {
        (
            ToolCall(id: id, name: "search_\(id)", arguments: [:]),
            ToolDescriptor(name: "search_\(id)", title: title, description: "", inputSchema: [:], access: .read)
        )
    }

    private func said(_ text: String) -> AssistantUpdate { .message(ChatMessage(role: .assistant, parts: [.text(text)])) }

    private func answer(_ assistant: FakeAssistant, onPartial: @Sendable (String) -> Void = { _ in }) async throws -> MeetingAnswer {
        try await MeetingAnswering.answer(request, with: assistant, in: conversations, onPartial: onPartial)
    }

    @Test func theLastMessageIsTheAnswer() async throws {
        let (search, tool) = call("a", "Buscar notas"), partials = MutexBox<[String]>([])
        let assistant = FakeAssistant(updates: [
            said("Vou procurar."), .toolStarted(search, tool), .toolFinished(.text("0,8%", callID: "a"), nil),
            said("Ficou"), said("Ficou em 0,8%."), .finished(.endTurn),
        ])
        let answer = try await answer(assistant) { text in partials.withLock { $0.append(text) } }
        #expect(answer == MeetingAnswer(text: "Ficou em 0,8%.", sources: ["Buscar notas"]))
        #expect(partials.withLock { $0 } == ["Vou procurar.", "Ficou", "Ficou em 0,8%."])
    }

    @Test func aFailedToolIsNotASource() async throws {
        let (first, firstTool) = call("a", "Notion"), (second, secondTool) = call("b", "Linear")
        let assistant = FakeAssistant(updates: [
            .toolStarted(first, firstTool), .toolFinished(.text("sem acesso", callID: "a", isError: true), nil),
            .toolStarted(second, secondTool), .toolFinished(.text("ok", callID: "b"), nil), said("Pronto."),
        ])
        #expect(try await answer(assistant).sources == ["Linear"])
    }

    /// "Search notes" is something to do, and not where the answer was found.
    @Test func whatIsPartOfNocthlyIsNamedAsAPlace() async throws {
        let names = ["notes_search", "notes_read", "meeting_current", "calendar_events"]
        let assistant = FakeAssistant(updates: names.flatMap { name -> [AssistantUpdate] in
            let tool = ToolDescriptor(name: name, title: "Search", description: "", inputSchema: [:], access: .read)
            return [.toolStarted(ToolCall(id: name, name: name, arguments: [:]), tool), .toolFinished(.text("ok", callID: name), nil)]
        } + [said("Pronto.")])
        #expect(try await answer(assistant).sources == [L("Notas", "Notes"), L("Agenda", "Calendar")])
    }

    @Test func recordedSpeechTravelsAsContextOfAReadOnlyTurn() async throws {
        let assistant = FakeAssistant(updates: [said("Ok.")])
        _ = try await answer(assistant)
        let context = try #require(assistant.received.withLock { $0 })
        #expect(context.notes == request.context)
        #expect(context.purpose == .meetingAnswer)
    }

    @Test func nothingStaysBehindAfterAnError() async {
        await #expect(throws: URLError.self) { try await answer(FakeAssistant(failure: URLError(.timedOut))) }
        #expect(conversations.titles.withLock { $0.isEmpty })
    }

    @Test func nothingStaysBehindAfterCancelling() async throws {
        let assistant = FakeAssistant(waits: true)
        let task = Task { try await answer(assistant) }
        while assistant.received.withLock({ $0 == nil }) { await Task.yield() }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(conversations.titles.withLock { $0.isEmpty })
    }
}
