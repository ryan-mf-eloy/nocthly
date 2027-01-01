import Foundation
import NocthlyCore
@testable import NocthlyAgents
import Testing

private struct Shelf: SkillsService {
    var all: [Skill]
    func skills() async -> [Skill] { all }
    func text(of skill: Skill) async throws -> SkillText { SkillText(instructions: "Comece pela conclusão.", files: ["modelo.md"]) }
    func file(_ path: String, of skill: Skill) async throws -> String {
        guard path == "modelo.md" else { throw SkillProblem.missing }
        return "O modelo"
    }
    func add(_ url: URL) async throws -> [Skill] { [] }
    func save(_ text: SkillText, replacing skill: Skill?) async throws -> Skill { throw SkillProblem.unreadable }
    func delete(_ skill: Skill) async throws {}
    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
}

@Suite struct SkillToolTests {
    private func skill(_ name: String, _ about: String = "Quando pedem um relatório", isOn: Bool = true, place: Skill.Place = .own) -> Skill {
        Skill(name: name, about: about, folder: URL(filePath: "/s").appending(path: name), place: place, isOn: isOn)
    }

    private func call(_ name: String, _ file: String? = nil) -> ToolCall {
        ToolCall(id: "1", name: SkillTool.name, arguments: file.map { ["name": .string(name), "file": .string($0)] } ?? ["name": .string(name)])
    }

    @Test func readsOnlyTheOnesThatAreOn() async {
        let shelf = Shelf(all: [skill("relatorio"), skill("outra", isOn: false)])
        let found = await SkillTool.run(call("relatorio"), shelf)
        #expect(!found.isError && found.text.contains("Comece pela conclusão.") && found.text.contains("modelo.md"))
        #expect(await SkillTool.run(call("relatorio", "modelo.md"), shelf).text == "O modelo")
        #expect(await SkillTool.run(call("outra"), shelf).isError)
        #expect(await SkillTool.run(call("relatorio", "../x"), shelf).isError)
    }

    @Test func thePersonsOwnWinsOverOneWithTheSameName() async {
        let shelf = Shelf(all: [skill("a"), skill("a", "Outra", place: .claude)])
        #expect(await shelf.active().map(\.place) == [.own])
    }

    @Test func theInstructionsOnlySayWhatEachOneIsFor() async throws {
        func text(_ skills: [Skill], isBrief: Bool = false) async -> String? {
            await PersonalContext(PersonalSources(skills: Shelf(all: skills)), usesMemory: false, projectID: nil, conversationID: UUID(), isBrief: isBrief).skill
        }
        let one = try #require(await text([skill("relatorio")]))
        #expect(one.contains("- relatorio: Quando pedem um relatório") && one.contains("skill_read") && !one.contains("Comece"))
        #expect(await text([]) == nil)
        let many = try #require(await text((0..<100).map { skill("s\($0)", String(repeating: "palavra ", count: 120)) }))
        #expect(many.count < 4_600)
    }

    /// It is the person who wrote it, or chose it. An error may repeat what somebody else wrote.
    @Test func whatASkillSaysIsNotMarkedAsFromOutside() {
        #expect(SkillTool.isTrusted(.text("x", callID: "1"), of: SkillTool.name))
        #expect(!SkillTool.isTrusted(.text("x", callID: "1", isError: true), of: SkillTool.name))
        #expect(!SkillTool.isTrusted(.text("x", callID: "1"), of: "notes_read") && !SkillTool.isTrusted(.text("x", callID: "1"), of: nil))
    }
}
