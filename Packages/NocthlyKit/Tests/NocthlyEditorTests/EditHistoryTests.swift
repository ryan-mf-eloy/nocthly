import Foundation
import Testing
@testable import NocthlyEditor

/// A text that tells its history about each change, as the text view does.
private struct Writer {
    var units: [UInt16]
    var selection: Range<Int>
    var history = EditHistory()
    var text: String { units.string }

    init(_ text: String = "") {
        units = Array(text)
        selection = units.count..<units.count
    }

    mutating func change(_ range: Range<Int>, _ new: String, isComposing: Bool = false) {
        let new = Array(new)
        history.record(range, old: Array(units[range]), new: new, selection: selection, isComposing: isComposing)
        units.replaceSubrange(range, with: new)
        selection = range.lowerBound + new.count..<range.lowerBound + new.count
    }

    mutating func type(_ text: String) { for character in text { change(selection, String(character)) } }
    mutating func deleteBackward() { change(selection.lowerBound - 1..<selection.lowerBound, "") }

    mutating func command(_ range: Range<Int>, _ new: String, selecting after: Range<Int>) {
        history.close()
        change(range, new)
        history.close(after: after, reveals: false)
        selection = after
    }

    mutating func undo() { travel(history.undo()) }
    mutating func redo() { travel(history.redo()) }

    private mutating func travel(_ move: EditHistory.Move?) {
        guard let edit = move?.edit else { return }
        units.replaceSubrange(edit.range, with: edit.replacement)
        selection = edit.selection
    }
}

struct EditHistoryTests {
    @Test func whatIsTypedInOneGoIsOneStep() {
        var writer = Writer("um ")
        writer.type("dois")
        writer.history.close()
        writer.type(" três")
        writer.undo()
        #expect(writer.text == "um dois" && writer.selection == 7..<7)
        writer.undo()
        #expect(writer.text == "um " && writer.selection == 3..<3)
        #expect(!writer.history.canUndo)
        writer.undo()
        writer.redo()
        writer.redo()
        #expect(writer.text == "um dois três" && writer.selection == 12..<12)
        #expect(!writer.history.canRedo)
    }

    @Test func deletingIsAnotherStep() {
        var writer = Writer()
        writer.type("abc")
        writer.deleteBackward()
        writer.deleteBackward()
        writer.type("d")
        #expect(writer.text == "ad")
        writer.undo()
        #expect(writer.text == "a")
        writer.undo()
        #expect(writer.text == "abc")
        writer.undo()
        #expect(writer.text.isEmpty)
    }

    @Test func typingOverASelectionBringsItBack() {
        var writer = Writer()
        writer.type("abc")
        writer.selection = 0..<3
        writer.type("xy")
        writer.undo()
        #expect(writer.text == "abc" && writer.selection == 0..<3)
    }

    @Test func typingSomewhereElseIsAnotherStep() {
        var writer = Writer("um dois")
        writer.type("!")
        writer.selection = 0..<0
        writer.type("e ")
        writer.undo()
        #expect(writer.text == "um dois!")
    }

    @Test func anAccentIsPartOfTheWord() {
        var writer = Writer()
        writer.type("caf")
        writer.change(3..<3, "´")
        writer.change(3..<4, "é", isComposing: true)
        writer.type("s")
        #expect(writer.text == "cafés")
        writer.undo()
        #expect(writer.text.isEmpty)
    }

    @Test func aCompositionThatIsGivenUpLeavesNothing() {
        var writer = Writer()
        writer.change(0..<0, "に")
        writer.change(0..<1, "にほ", isComposing: true)
        writer.change(0..<2, "", isComposing: true)
        #expect(!writer.history.canUndo)
    }

    @Test func commandsKeepTheirSelection() {
        var writer = Writer("um dois")
        writer.selection = 3..<7
        writer.command(3..<7, "**dois**", selecting: 5..<9)
        writer.type("x")
        writer.undo()
        #expect(writer.text == "um **dois**")
        writer.undo()
        #expect(writer.text == "um dois" && writer.selection == 3..<7)
        writer.redo()
        #expect(writer.text == "um **dois**" && writer.selection == 5..<9)
        let move = writer.history.undo()
        #expect(move?.reveals == false)
    }

    @Test func aNewChangeForgetsWhatWasUndone() {
        var writer = Writer()
        writer.type("a")
        writer.undo()
        writer.type("b")
        #expect(!writer.history.canRedo)
        writer.undo()
        #expect(writer.text.isEmpty)
    }

    @Test func theOldestStepsAreForgotten() {
        var writer = Writer()
        for _ in 0..<EditHistory.limit + 5 { writer.command(0..<0, "a", selecting: 1..<1) }
        while writer.history.canUndo { writer.undo() }
        #expect(writer.text == "aaaaa")
    }

    @Test(arguments: 1...40)
    func anyChangesCanBeUndoneAndMadeAgain(_ seed: UInt64) {
        var state = seed
        func random(_ limit: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(state >> 33) % limit
        }
        var writer = Writer("texto de partida")
        let start = writer.units
        for _ in 0..<200 {
            let position = random(3) == 0 ? random(writer.units.count + 1) : min(writer.selection.lowerBound, writer.units.count)
            let end = min(position + [0, 0, 0, 1, 4][random(5)], writer.units.count)
            writer.change(position..<end, ["", "a", "bc", "é", "👍"][random(5)], isComposing: random(4) == 0)
            if random(6) == 0 { writer.history.close() }
        }
        let end = writer.units
        while writer.history.canUndo { writer.undo() }
        #expect(writer.units == start)
        while writer.history.canRedo { writer.redo() }
        #expect(writer.units == end)
    }
}
