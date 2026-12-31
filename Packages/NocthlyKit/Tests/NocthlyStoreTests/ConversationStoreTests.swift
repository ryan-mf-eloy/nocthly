import Foundation
import NocthlyCore
import Testing
@testable import NocthlyStore

struct ConversationStoreTests {
    let store: ConversationStore

    init() throws { store = try ConversationStore(database: .inMemory()) }

    @Test func savesUpdatesAndOrders() async throws {
        var first = Conversation(title: "Primeira", createdAt: .day(1), updatedAt: .day(1), model: ModelRef(backend: .claudeCLI, model: "opus"), backendSessionID: "s1")
        let second = Conversation(title: "Segunda", createdAt: .day(2), updatedAt: .day(2))
        try await store.save(first)
        try await store.save(second)
        #expect(try await store.conversations(limit: 10) == [second, first])
        #expect(try await store.conversations(limit: 1) == [second])
        #expect(try await store.conversations(limit: -1).isEmpty)

        first.updatedAt = .day(3)
        first.model = nil
        try await store.save(first)
        #expect(try await store.conversations(limit: 10) == [first, second])
        #expect(try await store.conversation(id: first.id) == first)
        #expect(try await store.conversation(id: UUID()) == nil)
    }

    @Test func aConversationThatHadNotesNeverForgetsIt() async throws {
        var conversation = Conversation(title: "Reunião", updatedAt: .day(1))
        try await store.save(conversation)
        #expect(try await store.conversation(id: conversation.id)?.hasNotes == false)
        conversation.hasNotes = true
        try await store.save(conversation)
        conversation.hasNotes = false
        try await store.save(conversation)
        #expect(try await store.conversation(id: conversation.id)?.hasNotes == true)
    }

    @Test func rewindForgetsTheEndOfAConversation() async throws {
        let conversation = Conversation(title: "Plano", updatedAt: .day(1), backendSessionID: "s1")
        let other = Conversation(updatedAt: .day(1), backendSessionID: "s2")
        try await store.save(conversation)
        try await store.save(other)
        // Saved out of the order of their dates: position is what counts.
        let messages = [3, 1, 2].map { ChatMessage(role: .user, parts: [.text("\($0)")], createdAt: .day($0)) }
        for message in messages { try await store.save(message, in: conversation.id) }
        try await store.save(messages[1], in: other.id)

        try await store.rewind(conversation.id, before: UUID())
        #expect(try await store.messages(in: conversation.id) == messages)
        #expect(try await store.conversation(id: conversation.id)?.backendSessionID == "s1")

        try await store.rewind(conversation.id, before: messages[1].id)
        #expect(try await store.messages(in: conversation.id) == [messages[0]])
        #expect(try await store.conversation(id: conversation.id)?.backendSessionID == nil)
        #expect(try await store.conversation(id: conversation.id)?.title == "Plano")
        #expect(try await store.messages(in: other.id) == [messages[1]])
        #expect(try await store.conversation(id: other.id)?.backendSessionID == "s2")
    }

    @Test func messagesKeepEveryPartAndTheirPosition() async throws {
        let conversation = Conversation(updatedAt: .day(5))
        try await store.save(conversation)
        let result = ToolResult(
            callID: "1", content: [.text("ok"), .image(ImageAttachment(data: pngBytes, mimeType: "image/png")), .link(url: "https://a.com/x", title: nil)],
            structured: ["n": 1.5, "itens": [1, true, nil]], isError: true
        )
        var messages = [
            ChatMessage(role: .user, parts: [.image(ImageAttachment(data: pngBytes, mimeType: "image/png")), .text("olá \"mundo\" 🚀")], createdAt: .day(1)),
            ChatMessage(
                role: .assistant,
                parts: [.reasoning(text: "hm", signature: "abc=="), .toolCall(ToolCall(id: "1", name: "notes_search", arguments: ["q": "x"]))],
                createdAt: .day(2), model: ModelRef(backend: .anthropicAPI, model: "claude")
            ),
            ChatMessage(role: .tool, parts: [.toolResult(result)], createdAt: .day(3)),
        ]
        for message in messages { try await store.save(message, in: conversation.id) }
        #expect(try await store.messages(in: conversation.id) == messages)

        messages[0].parts = [.text("editada")]
        try await store.save(messages[0], in: conversation.id)
        #expect(try await store.messages(in: conversation.id) == messages)
        #expect(try await store.conversation(id: conversation.id)?.updatedAt == .day(5), "older messages do not change the order")
    }

    @Test func whatWasDoneOnTheWidgetsStaysWithItsConversation() async throws {
        let conversation = Conversation(updatedAt: .day(1)), other = Conversation(updatedAt: .day(1))
        try await store.save(conversation)
        try await store.save(other)
        func deed(_ kind: WidgetAction.Kind, day: Double) -> WidgetDeed {
            WidgetDeed(
                date: .day(day), action: WidgetAction(kind: kind, connectionID: UUID(), tool: "do_it", arguments: ["body": "olá"], thing: "acme/app#42"),
                said: "olá", service: "GitHub", account: "ana", row: .init(id: "1", title: "Trava", detail: .issue(.init(state: .merged))),
                event: CalendarEvent(id: "e", title: "Café", start: .day(2), end: .day(2), reply: .accepted)
            )
        }
        let deeds = [deed(.comment, day: 3), deed(.merge, day: 2)]
        for deed in deeds { try await store.save(deed, in: conversation.id) }
        #expect(try await store.deeds(in: conversation.id) == deeds)
        #expect(try await store.deeds(in: other.id).isEmpty)
        #expect(try await store.conversation(id: conversation.id)?.updatedAt == .day(1), "only messages move a conversation")

        try await store.delete(id: conversation.id)
        #expect(try await store.deeds(in: conversation.id).isEmpty)
        await #expect(throws: StoreError.conversationNotFound) { try await store.save(deeds[0], in: conversation.id) }
    }

    @Test func aNewMessageMovesTheConversationUp() async throws {
        let quiet = Conversation(title: "a", updatedAt: .day(2)), active = Conversation(title: "b", updatedAt: .day(1))
        try await store.save(quiet)
        try await store.save(active)
        try await store.save(ChatMessage(role: .user, parts: [.text("oi")], createdAt: .day(3)), in: active.id)
        #expect(try await store.conversations(limit: 10).map(\.id) == [active.id, quiet.id])
    }

    @Test func deletingRemovesTheMessages() async throws {
        let conversation = Conversation()
        try await store.save(conversation)
        try await store.save(.user("oi"), in: conversation.id)
        let changes = store.changes()
        try await store.delete(id: conversation.id)
        #expect(await receivesChange(changes))
        #expect(try await store.messages(in: conversation.id).isEmpty)
        // An answer that arrives late does not bring the conversation back.
        await #expect(throws: StoreError.conversationNotFound) { try await store.save(.user("tarde"), in: conversation.id) }
        #expect(try await store.conversations(limit: 10).isEmpty)
    }
}
