import Foundation
import NocthlyCore
import NocthlyDemo
import Testing
@testable import AssistantFeature

@MainActor @Suite struct MentionModelTests {
    private func model(_ change: (inout AppServices) -> Void = { _ in }) -> MentionModel {
        var services = AppServices.demo()
        change(&services)
        return MentionModel(services: services, now: { DemoData.now })
    }

    @Test func showsSomethingOfEachKindBeforeAnythingIsTyped() async {
        let found = await model().find("", in: nil)
        #expect(Set(found.map(\.kind)).isSuperset(of: [.note, .meeting, .event, .connection]))
        #expect(found.count <= 12 && Set(found.map(\.id)).count == found.count)
    }

    @Test func theNameCountsMoreThanWhatItIs() {
        func rank(_ name: String, _ detail: String, _ query: String) -> Int? {
            MentionModel.rank(MessageReference(kind: .connection, target: name, name: name, detail: detail), query)
        }
        #expect(rank("Reunião semanal", "", "reuniao") == 0 && rank("Ata da reunião", "", "reuniao") == 1)
        #expect(rank("Linear", "ana@exemplo", "ana") == 3 && rank("Linear", "", "xyz") == nil)
    }

    @Test func onlyReadsWhileSomebodyLooks() async {
        let model = model()
        await model.look(in: nil)
        #expect(model.items.isEmpty && model.chosen == nil)
        model.field.query = ""
        await model.look(in: nil)
        #expect(!model.items.isEmpty)
        model.move(by: -1)
        #expect(model.chosen == model.items.last)
        model.move(by: 1)
        #expect(model.chosen == model.items.first)
        model.field.query = nil
        await model.look(in: nil)
        #expect(model.items.isEmpty)
    }

    @Test func aSkillThatIsOffIsNotThere() async {
        let names = await model().find("skill", in: nil).filter { $0.kind == .skill }.map(\.target)
        #expect(names.contains("status-report") && !names.contains("frontend-design"))
    }

    @Test func onlyWhatIsStillInTheTextGoesAlong() {
        var draft = ComposerDraft()
        let first = draft.mention(MessageReference(kind: .note, target: "1", name: "Plano"))
        let second = draft.mention(MessageReference(kind: .meeting, target: "2", name: "Plano"))
        #expect(first == "@Plano" && second == "@Plano (2)")
        #expect(draft.mention(MessageReference(kind: .note, target: "1", name: "Plano")) == "@Plano", "the same one again")
        draft.text = "Compare \(second) com o resto"
        #expect(draft.context.references.map(\.target) == ["2"])
        draft.text += " e \(first)"
        #expect(draft.context.references.map(\.target) == ["1", "2"])
    }

    @Test func wordsGoInLines() {
        let words: [(width: CGFloat, breaks: Bool)] = [(40, false), (40, false), (40, false), (0, true), (10, false), (300, false)]
        let (places, count) = WordFlow.places(words, width: 100, lineHeight: 20)
        #expect(places.map(\.minY) == [0, 0, 20, 20, 40, 60] && count == 4 && places.last?.width == 100)
    }
}
