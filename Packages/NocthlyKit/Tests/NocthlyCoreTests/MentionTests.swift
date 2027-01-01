import Foundation
import NocthlyCore
import Testing

@Suite struct MentionTests {
    private func reference(_ name: String, _ kind: MessageReference.Kind = .note) -> MessageReference { MessageReference(kind: kind, target: name, name: name) }

    @Test func findsTheLongestNameAndNoAddress() {
        let plan = reference("Plano"), launch = reference("Plano de lançamento"), linear = reference("Linear", .connection)
        let text = "Veja @Plano de lançamento, @Plano e ana@Linear. @Lineares? @Linear"
        #expect(MentionText.pieces(of: text, [plan, launch, linear]) == [
            .text("Veja "), .reference(launch), .text(", "), .reference(plan), .text(" e ana@Linear. @Lineares? "), .reference(linear),
        ])
        #expect(MentionText.pieces(of: "sem nada", [plan]) == [.text("sem nada")] && MentionText.pieces(of: "", []).isEmpty)
    }

    @Test(arguments: [
        ("@", ""), ("Resuma @pla", "pla"), ("(@plano de", "plano de"), ("ana@exemplo", nil), ("@ nada", nil), ("@um\ndois", nil), ("sem", nil), ("@fim  ", nil),
    ] as [(String, String?)])
    func knowsWhatIsBeingLookedFor(text: String, query: String?) {
        #expect(MentionText.query(in: text, before: text.endIndex).map { String(text[$0]) } == query)
    }

    @Test func aNameIsOneShortLine() {
        let long = reference("Reunião\ncom  " + String(repeating: "a", count: 90))
        #expect(long.name.count == 48 && long.name.hasPrefix("Reunião com a") && long.name.hasSuffix("…"))
    }

    @Test func staysWithTheMessage() throws {
        let message = ChatMessage(role: .user, parts: [.reference(reference("Plano")), .text("@Plano")])
        let again = try JSONDecoder().decode(ChatMessage.self, from: JSONEncoder().encode(message))
        #expect(again == message && again.references.map(\.mention) == ["@Plano"] && again.text == "@Plano")
    }
}
