import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAgents

@Suite struct ConversationHistoryTests {
    private func calls(_ ids: String...) -> ChatMessage {
        ChatMessage(role: .assistant, parts: ids.map { .toolCall(ToolCall(id: $0, name: "t", arguments: [:])) })
    }
    private func results(_ ids: String..., text: String = "r") -> ChatMessage {
        ChatMessage(role: .tool, parts: ids.map { .toolResult(.text(text, callID: $0)) })
    }
    private func shape(_ messages: [ChatMessage]) -> [String] {
        messages.map { message in
            message.role.rawValue + ":" + message.parts.map { part in
                switch part {
                case .text(let text): String(text.prefix(4))
                case .toolCall(let call): call.id
                case .toolResult(let result): result.callID + (result.isError ? "!" : "")
                case .image, .file, .reference, .reasoning: "?"
                }
            }.joined(separator: ",")
        }
    }

    @Test func completesCallsAndDropsOrphans() {
        let messages: [ChatMessage] = [
            results("ghost"), .user("a"), calls("1", "2"), results("2"), results("1"), calls("3"), .user("b"), calls("4", "5"), results("4", "x"),
        ]
        #expect(shape(ConversationHistory.completed(messages)) == [
            "user:a", "assistant:1,2", "tool:1,2", "assistant:3", "tool:3!", "user:b", "assistant:4,5", "tool:4,5!",
        ])
    }

    @Test func trimsWholeTurnsOnly() {
        let turn = { (index: Int) -> [ChatMessage] in
            [.user("u\(index)" + String(repeating: "x", count: 98)), self.calls("c\(index)"), self.results("c\(index)", text: String(repeating: "y", count: 98))]
        }
        let messages = (0..<10).flatMap(turn)
        let kept = ConversationHistory.prepared(messages, budget: 1000)
        #expect(kept.count < messages.count)
        #expect(kept.first?.role == .user)
        #expect(kept.count % 3 == 0)
        #expect(shape(kept).suffix(3) == ["user:u9xx", "assistant:c9", "tool:c9"])
        #expect(ConversationHistory.prepared(messages, budget: 100_000) == messages)
    }

    @Test func bigImagesFitInOneRequest() {
        func sent(_ bytes: Int) -> [ImageAttachment] {
            let image = ImageAttachment(data: Data(count: bytes), mimeType: "image/png")
            let history = ConversationHistory.prepared((0..<20).map { .user("\($0)", images: [image]) })
            return history.flatMap(\.parts).compactMap { if case .image(let image) = $0 { image } else { nil } }
        }
        let big = sent(3_000_000)
        #expect(!big.isEmpty)
        // Claude refuses requests over 32 MB, and images travel as base64.
        #expect(big.map(\.data.count).reduce(0, +) * 4 / 3 < 30_000_000)
        #expect(sent(100_000).count == 20)
    }

    @Test func theCutStaysInPlaceWhileTheConversationGrows() {
        let messages = (0..<60).map { ChatMessage.user("\($0)" + String(repeating: "x", count: 100)) }
        let starts = (20...60).map { ConversationHistory.trimmed(Array(messages.prefix($0)), budget: 2000).first?.id }
        #expect(Set(starts).count <= 7)
        for count in 20...60 {
            #expect(ConversationHistory.trimmed(Array(messages.prefix(count)), budget: 2000).map(\.text.count).reduce(0, +) <= 2000)
        }
    }

    @Test func aHugeTurnLosesItsOldestResultsFirst() {
        let long = String(repeating: "y", count: 900)
        let messages: [ChatMessage] = [.user("a"), calls("1"), results("1", text: long), calls("2"), results("2", text: long), calls("3"), results("3", text: long)]
        let kept = ConversationHistory.prepared(messages, budget: 2000)
        #expect(shape(kept) == shape(messages))
        #expect(kept[2].parts != messages[2].parts)
        #expect(kept[4] == messages[4])
        #expect(kept[6] == messages[6])
        #expect(ConversationHistory.prepared(messages, budget: 100)[6] == messages[6])
    }

    @Test func fitsTheOnDeviceModel() {
        let request = AgentRequest(model: "", system: "Regras", messages: [
            .user(String(repeating: "a", count: 90)), ChatMessage(role: .assistant, parts: [.text("resposta")]), calls("1"), .user("última"),
        ])
        let short = OnDevicePrompt(request, limit: 60)
        #expect(short.instructions == "Regras")
        #expect(short.prompt == "Assistant: resposta\n\nPerson: última")
        #expect(OnDevicePrompt(AgentRequest(model: "", system: "", messages: [.user("só isso")])).prompt == "só isso")
        let cut = OnDevicePrompt(AgentRequest(model: "", system: "", messages: [.user("início" + String(repeating: "x", count: 20_000) + "fim")]))
        #expect(cut.prompt.count <= OnDevicePrompt.limit)
        #expect(cut.prompt.hasPrefix("início") && cut.prompt.hasSuffix("fim"))
    }

    @Test func cleansTitles() {
        #expect(ConversationTitle.cleaned("\n# \"Orçamento de março.\"\nmais") == "Orçamento de março")
        #expect(ConversationTitle.cleaned("  ") == "")
        let long = ConversationTitle.provisional(from: "Preciso que você encontre todas as notas sobre o orçamento")
        #expect(long == "Preciso que você encontre todas as…")
        #expect(!ConversationTitle.provisional(from: "\n").isEmpty)
    }
}
