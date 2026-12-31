import Foundation
import Testing
@testable import NocthlyEditor

struct TypingRulesTests {
    @Test func pairsCloseThemselves() {
        #expect(typing("(", into: "^") == "(^)")
        #expect(typing("(a)", into: "^") == "(a)^")
        #expect(typing("`a` b", into: "^") == "`a` b^")
        #expect(typing("**a** b", into: "^") == "**a** b^")
        #expect(typing("***a***", into: "^") == "***a***^")
        #expect(typing("~~a~~", into: "^") == "~~a~~^")
        #expect(typing("ele disse \"oi\".", into: "^") == "ele disse \"oi\".^")
        #expect(typing("[a](b)", into: "^") == "[a](b)^")
        #expect(typing("[[Nota]]", into: "^") == "[[Nota]]^")
        #expect(typing("(a (b))", into: "^") == "(a (b))^")
    }

    @Test func pairsStayOutOfTheWay() {
        #expect(typing("(", into: "^palavra") == "(^palavra")
        #expect(typing("\"", into: "^palavra") == "\"^palavra")
        #expect(typing("d'água, it's", into: "^") == "d'água, it's^")
        #expect(typing("27\"", into: "^") == "27\"^")
        #expect(typing("2**3", into: "^") == "2**3^")
        #expect(typing("* item", into: "^") == "* item^")
        #expect(typing("a * b", into: "^") == "a * b^")
        #expect(typing("\\(", into: "^") == "\\(^")
        #expect(typing(":)", into: "^") == ":)^")
        #expect(typing("a) b", into: "^") == "a) b^")
    }

    @Test func aTypedCloserOnlyMovesOverItsOwnPair() {
        #expect(typing(")", into: "(a^") == "(a)^")
        #expect(typing(")", into: "(a)^)") == "(a))^)")
        #expect(typing("\"", into: "\"a^\"") == "\"a\"^")
        #expect(typing("*", into: "**a^**") == "**a*^*")
    }

    @Test func aSelectionIsWrapped() {
        #expect(typing("*", into: "um ‹dois›") == "um *‹dois›*")
        #expect(typing("**", into: "um ‹dois›") == "um **‹dois›**")
        #expect(typing("[[", into: "‹Nota›") == "[[‹Nota›]]")
        #expect(typing("(", into: "‹a›") == "(‹a›)")
        #expect(typing("x", into: "‹a›") == "x^")
        #expect(typing("*", into: "```\n‹a›\n```") == "```\n*^\n```")
        #expect(typing("{", into: "‹a›") == "{^")
    }

    @Test func codeHasPairsOfItsOwn() {
        #expect(typing("f({'", into: "```\n^\n```") == "```\nf({'^'})\n```")
        #expect(typing("**", into: "```\n^\n```") == "```\n**^\n```")
        #expect(typing("(", into: "`a^`") == "`a(^)`")
    }

    @Test func threeBackticksBringTheClosingFence() {
        #expect(typing("```", into: "^") == "```^\n```")
        #expect(typing("```swift\nlet a = 1", into: "antes\n^\ndepois") == "antes\n```swift\nlet a = 1^\n```\ndepois")
        #expect(typing("```", into: "```\ncódigo\n^") == "```\ncódigo\n```^")
        #expect(typing("```", into: "> ^") == "> ```^\n> ```")
    }

    @Test func bracketsMakeATask() {
        #expect(typing("[] comprar", into: "^") == "- [ ] comprar^")
        #expect(typing("- [] comprar", into: "^") == "- [ ] comprar^")
        #expect(typing("- [ ] comprar", into: "^") == "- [ ] comprar^")
        #expect(typing("a [] b", into: "^") == "a [] b^")
    }

    @Test func aWholeListIsTyped() {
        #expect(typing("- [ ] um\ndois\n\nfim", into: "^") == "- [ ] um\n- [ ] dois\nfim^")
        #expect(typing("1. a\nb\nc", into: "^") == "1. a\n2. b\n3. c^")
        #expect(typing("> a\nb\n\nc", into: "^") == "> a\n> b\nc^")
    }

    @Test func backspaceRemovesAnEmptyPair() {
        let backspace = { edited($0, TypingRules.deleteBackward) }
        #expect(backspace("(^)") == "^")
        #expect(backspace("[[^]]") == "[^]")
        #expect(backspace("**^**") == "*^*")
        #expect(backspace("`^`") == "^")
        #expect(backspace("\"^\"") == "^")
        #expect(backspace("(a^)") == nil)
        #expect(backspace("**a**^") == nil)
        #expect(backspace("**^*") == nil)
    }
}

struct TriggerTests {
    private func opens(_ text: String) -> Bool {
        let marked = Marked(text)
        return SlashTrigger.opens(in: marked.document, caret: marked.selection.lowerBound)
    }

    private func query(_ text: String) -> String? {
        let marked = Marked(text)
        return LinkTrigger.query(in: marked.document, caret: marked.selection.lowerBound).map { query in
            "\(query.text)|\(marked.document.units.string(query.range))"
        }
    }

    @Test func slashOpensWhereAWordBegins() {
        #expect(opens("/^"))
        #expect(opens("texto /^"))
        #expect(opens("- /^"))
        #expect(!opens("e/^"))
        #expect(!opens("https:/^"))
        #expect(!opens("```\n/^"))
        #expect(!opens("/a^"))
    }

    @Test func slashQueryFollowsTheCaret() {
        let document = MarkdownDocument("a /título 1\nb")
        #expect(SlashTrigger.query(in: document, start: 2, caret: 11)?.text == "título 1")
        #expect(SlashTrigger.query(in: document, start: 2, caret: 3)?.text == "")
        #expect(SlashTrigger.query(in: document, start: 2, caret: 2) == nil)
        #expect(SlashTrigger.query(in: document, start: 2, caret: 12) == nil)
        #expect(SlashTrigger.query(in: MarkdownDocument("/ a"), start: 0, caret: 2) == nil)
    }

    @Test func linkQueries() {
        #expect(query("[[^") == "|[[")
        #expect(query("veja [[Reu^]] já") == "Reu|[[Reu]]")
        #expect(query("[[Reu^nião]]") == "Reu|[[Reunião]]")
        #expect(query("[[a]] ^") == nil)
        #expect(query("[a^") == nil)
        #expect(query("`[[a^`") == nil)
        #expect(query("```\n[[a^") == nil)
        #expect(query("[[a\nb^") == nil)
    }

    @Test func choosingANoteClosesTheLink() throws {
        let marked = Marked("veja [[Reu^]] já")
        let query = try #require(LinkTrigger.query(in: marked.document, caret: marked.selection.lowerBound))
        #expect(marked.applying(LinkTrigger.edit(linking: "Reunião [A]", for: query)).description == "veja [[Reunião (A)]]^ já")
    }
}

struct FinderTests {
    @Test func ignoresCaseAndAccents() {
        let ranges = TextFinder.ranges(of: "acao", in: "Ação, AÇÃO e reac\u{327}a\u{303}o 👩‍👩‍👧 ação")
        #expect(ranges.count == 4)
        #expect(ranges.last == 31..<35)
        #expect(TextFinder.ranges(of: "", in: "a").isEmpty)
    }

    @Test func movesInACircle() {
        var finder = TextFinder()
        finder.search("a", in: "a b a b a", from: 3)
        #expect(finder.current == 1)
        finder.move(by: 1)
        finder.move(by: 1)
        #expect(finder.currentMatch == 0..<1)
        finder.move(by: -1)
        #expect(finder.current == 2)
        finder.search("z", in: "a", from: 0)
        finder.move(by: 1)
        #expect(finder.current == nil)
    }

    @Test func movingOnlyTouchesTwoMatches() {
        var finder = TextFinder()
        let empty = finder
        finder.search("a", in: "a b a b a", from: 0)
        #expect(finder.changes(since: empty) == [0..<9])
        let first = finder
        finder.move(by: 1)
        #expect(finder.changes(since: first) == [0..<1, 4..<5])
        #expect(finder.changes(since: finder).isEmpty)
        let second = finder
        finder.search("b", in: "a b a b a", from: 0)
        #expect(finder.changes(since: second) == [0..<9, 2..<7])
    }

    @Test func replaces() throws {
        var state = Marked("um dois um dois um^")
        var finder = TextFinder()
        finder.search("um", in: state.document.text, from: 0)
        state = state.applying(try #require(finder.replacingCurrent(with: "três")))
        #expect(state.description == "três^ dois um dois um")
        finder.search("um", in: state.document.text, from: state.selection.lowerBound)
        #expect(finder.current == 0)
        state = state.applying(try #require(finder.replacingAll(with: "x", in: state.document.units, selection: state.selection)))
        #expect(state.description == "três^ dois x dois x")
    }

    @Test func replacingAllCanGrowTheText() throws {
        let state = Marked("aaa^")
        var finder = TextFinder()
        finder.search("a", in: "aaa", from: 0)
        #expect(state.applying(try #require(finder.replacingAll(with: "aa", in: state.document.units, selection: state.selection))).document.text == "aaaaaa")
    }
}

struct SmallRulesTests {
    @Test func undoStepsFollowTheRhythmOfTyping() {
        var grouping = UndoGrouping()
        var steps: [Bool] = []
        for (text, time) in [("a", 0), ("b", 0.2), ("c", 2), ("\n", 2.1)] { steps.append(grouping.startsNewStep(typing: text, at: time)) }
        #expect(steps == [true, false, true, true])
        steps = (0..<UndoGrouping.length + 1).map { grouping.startsNewStep(typing: "x", at: 2.2 + Double($0) / 100) }
        #expect(!steps.contains(true))
        let atSpace = grouping.startsNewStep(typing: " ", at: 2.9)
        #expect(atSpace)
        grouping.reset()
        let afterReset = grouping.startsNewStep(typing: "x", at: 3)
        #expect(afterReset)
    }

    @Test func shortcuts() {
        #expect(EditorShortcut(characters: "b", modifiers: .command) == .format(.bold))
        #expect(EditorShortcut(characters: "X", modifiers: [.command, .shift]) == .format(.strikethrough))
        #expect(EditorShortcut(characters: "L", modifiers: [.command, .shift]) == .format(.taskList))
        #expect(EditorShortcut(characters: "Z", modifiers: [.command, .shift]) == .redo)
        #expect(EditorShortcut(characters: "b", modifiers: []) == nil)
        #expect(EditorShortcut(characters: "b", modifiers: [.command, .control]) == nil)
        #expect(EditorShortcut(characters: nil, modifiers: .command) == nil)
    }

    @Test func differencesNeverCutACharacter() {
        let emoji = TextEdit.difference(from: Array("a👍".utf16), to: Array("a👎".utf16), selection: 0..<0)
        #expect(emoji.range == 1..<3)
        let breaks = TextEdit.difference(from: Array("a\r\nb".utf16), to: Array("a\nb".utf16), selection: 0..<0)
        #expect(breaks.range == 1..<3 && breaks.replacement == [10])
        #expect(TextEdit.difference(from: [97], to: [97], selection: 0..<0).changesText == false)
    }
}
