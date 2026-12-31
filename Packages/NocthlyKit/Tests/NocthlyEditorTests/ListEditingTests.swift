import Foundation
import Testing
@testable import NocthlyEditor

private func newline(_ text: String) -> String? { edited(text, ListEditing.newline) }
private func indent(_ text: String) -> String? { edited(text) { ListEditing.shift(in: $0, selection: $1, deeper: true) } }
private func outdent(_ text: String) -> String? { edited(text) { ListEditing.shift(in: $0, selection: $1, deeper: false) } }
private func backspace(_ text: String) -> String? { edited(text, ListEditing.deleteBackward) }

struct NewlineTests {
    @Test func continuesLists() {
        #expect(newline("- um^") == "- um\n- ^")
        #expect(newline("* um^") == "* um\n* ^")
        #expect(newline("  + um^") == "  + um\n  + ^")
        #expect(newline("- [x] feito^") == "- [x] feito\n- [ ] ^")
        #expect(newline("9. nove^") == "9. nove\n10. ^")
        #expect(newline("3) três^") == "3) três\n4) ^")
        #expect(newline("1. [x] a^") == "1. [x] a\n2. [ ] ^")
    }

    @Test func splitsAnItemAtTheCaret() {
        #expect(newline("- um ^ dois") == "- um \n- ^dois")
        #expect(newline("- ^um") == "- \n- ^um")
        #expect(newline("- a‹bc›d") == "- a\n- ^d")
    }

    @Test func leavesAnEmptyItem() {
        #expect(newline("- um\n- ^") == "- um\n^")
        #expect(newline("- [ ] ^") == "^")
        #expect(newline("- um\n  - ^") == "- um\n- ^")
        #expect(newline("1. um\n2. ^\n3. três") == "1. um\n^\n2. três")
    }

    @Test func numbersAfterTheNewItemFollow() {
        #expect(newline("1. a^\n2. b\n3. c\n\ntexto\n\n7. z") == "1. a\n2. ^\n3. b\n4. c\n\ntexto\n\n7. z")
        #expect(newline("1. a^\n\n2. b") == "1. a\n2. ^\n\n3. b")
        #expect(newline("5. a^\n   - x\n6. b") == "5. a\n6. ^\n   - x\n7. b")
    }

    @Test func wideNumbersPushWhatIsNestedInThem() {
        #expect(newline("8. a^\n9. b\n   - x\n     y\n10. c") == "8. a\n9. ^\n10. b\n    - x\n      y\n11. c")
    }

    @Test func continuesQuotesAndLeavesThem() {
        #expect(newline("> um^") == "> um\n> ^")
        #expect(newline(">um^") == ">um\n> ^")
        #expect(newline("> um\n> ^") == "> um\n^")
        #expect(newline("> > um\n> > ^") == "> > um\n> ^")
        #expect(newline("> - um^") == "> - um\n> - ^")
        #expect(newline("> - ^") == "> ^")
    }

    @Test func codeKeepsItsIndentation() {
        #expect(newline("```\n    a^") == "```\n    a\n    ^")
        #expect(newline("```\na^") == nil)
        #expect(newline("```\n- a^\n```") == nil)
        #expect(newline("```swift^") == "```swift\n^\n```")
        #expect(newline("```swift^\n```") == nil)
        #expect(newline("> ```^") == "> ```\n> ^\n> ```")
    }

    @Test func plainTextIsLeftAlone() {
        for text in ["texto^", "# título^", "^- um", "-^ um", "^> um", "---^", "^"] { #expect(newline(text) == nil) }
    }

    @Test func usesTheLineBreakOfTheDocument() {
        #expect(newline("a\r\n- um^") == "a\r\n- um\r\n- ^")
    }

    @Test func aSoftBreakStaysInTheItem() {
        let soft = { edited($0) { ListEditing.softBreak(in: $0, selection: $1) } }
        #expect(soft("- um^") == "- um\n  ^")
        #expect(soft("> um^") == "> um\n> ^")
        #expect(soft("um^") == "um\n^")
    }
}

struct IndentTests {
    @Test func anItemHangsFromTheOneAbove() {
        #expect(indent("- a\n- b^") == "- a\n  - b^")
        #expect(indent("1. a\n2. b^\n3. c") == "1. a\n   1. b^\n2. c")
        #expect(indent("- a\n  - b\n- c^") == "- a\n  - b\n  - c^")
        #expect(indent("- a\n    - b\n- c^") == "- a\n    - b\n    - c^")
        #expect(indent("- a\n  - b^") == nil)
        #expect(indent("- a^") == "  - a^")
        #expect(indent("texto^") == nil)
    }

    @Test func childrenComeAlong() {
        #expect(indent("- a\n- b^\n  - c\n    texto\n- d") == "- a\n  - b^\n    - c\n      texto\n- d")
        #expect(outdent("- a\n  - b^\n    - c\n  - d") == "- a\n- b^\n  - c\n  - d")
    }

    @Test func outdentGoesToTheLevelAbove() {
        #expect(outdent("- a\n    - b^") == "- a\n- b^")
        #expect(outdent("1. a\n   1. b\n   2. c^\n2. d") == "1. a\n   1. b\n2. c^\n3. d")
        #expect(outdent("- a^") == nil)
    }

    @Test func severalItemsAtOnce() {
        #expect(indent("- a\n- ‹b\n- c›") == "- a\n  - ‹b\n  - c›")
        #expect(outdent("- a\n  - ‹b\n  - c›") == "- a\n- ‹b\n- c›")
    }

    @Test func tabsStayTabs() {
        #expect(indent("- a\n\t- b\n- c^") == "- a\n\t- b\n\t- c^")
        #expect(outdent("- a\n\t- b^") == "- a\n- b^")
    }

    @Test func insideQuotes() {
        #expect(indent("> - a\n> - b^") == "> - a\n>   - b^")
    }

    @Test func codeMovesByFourSpaces() {
        #expect(indent("```\n^a\n```") == "```\n    ^a\n```")
        #expect(indent("```\n‹a\nb›\n```") == "```\n    ‹a\n    b›\n```")
        #expect(outdent("```\n      a^\n```") == "```\n  a^\n```")
    }
}

struct BackspaceTests {
    @Test func aMarkerGoesInOneStep() {
        #expect(backspace("- ^um") == "^um")
        #expect(backspace("- [ ] ^um") == "^um")
        #expect(backspace("## ^um") == "^um")
        #expect(backspace("> ^um") == "^um")
        #expect(backspace("> > ^um") == "> ^um")
        #expect(backspace("> - ^um") == "> ^um")
        #expect(backspace("- a\n  - ^b") == "- a\n- ^b")
    }

    @Test func elsewhereItIsAPlainBackspace() {
        for text in ["- u^m", "texto^", "^texto", "- ‹um›", "```\n- ^a"] { #expect(backspace(text) == nil) }
    }
}

struct TaskTests {
    @Test func togglesTheBox() {
        let toggle = { edited($0) { ListEditing.toggleTask(at: $0.lineIndex(at: $1.lowerBound), in: $0, selection: $1) } }
        #expect(toggle("- [ ] a^") == "- [x] a^")
        #expect(toggle("> 1. [X] a^") == "> 1. [ ] a^")
        #expect(toggle("- a^") == nil)
    }
}

struct TableEditingTests {
    private func tab(_ text: String, backwards: Bool = false) -> String? {
        edited(text) { TableEditing.moveToCell(in: $0, caret: $1.upperBound, backwards: backwards) }
    }

    @Test func tabVisitsTheCells() {
        let table = "| a | b |\n| - | - |\n| c |  |"
        #expect(tab(table.replacing("a ", with: "a^ ")) == table.replacing("| b |", with: "| ‹b› |"))
        #expect(tab(table.replacing(" b ", with: " b^ ")) == table.replacing("| c |", with: "| ‹c› |"))
        #expect(tab(table.replacing("c ", with: "c^ ")) == "| a | b |\n| - | - |\n| c | ^ |")
        #expect(tab(table.replacing("c ", with: "c^ "), backwards: true) == table.replacing("| b |", with: "| ‹b› |"))
        #expect(tab(table.replacing("a ", with: "a^ "), backwards: true) == nil)
        #expect(tab("texto^") == nil)
    }

    @Test func tabAfterTheLastCellAddsARow() {
        #expect(tab("| a | b |\n| - | - |\n| c | d^ |\nfim") == "| a | b |\n| - | - |\n| c | d |\n| ^ |  |\nfim")
        #expect(tab("| a | b^ |\n| - | - |") == "| a | b |\n| - | - |\n| ^ |  |")
    }

    @Test func returnAddsARowAndLeavesAnEmptyOne() {
        #expect(newline("| a | b^ |\n| - | - |\n| c | d |") == "| a | b |\n| - | - |\n| ^ |  |\n| c | d |")
        #expect(newline("| a | b |\n| - | - |\n| c | d^ |") == "| a | b |\n| - | - |\n| c | d |\n| ^ |  |")
        #expect(newline("| a | b |\n| - | - |\n|  | ^ |") == "| a | b |\n| - | - |\n^")
    }

    @Test func spreadsheetsBecomeTables() {
        #expect(TableEditing.markdown(fromTabSeparated: "a\tb\n1\t2|3\n") == "| a | b |\n| --- | --- |\n| 1 | 2\\|3 |")
        #expect(TableEditing.markdown(fromTabSeparated: "a\tb") == nil)
        #expect(TableEditing.markdown(fromTabSeparated: "a\tb\nc") == nil)
    }
}
