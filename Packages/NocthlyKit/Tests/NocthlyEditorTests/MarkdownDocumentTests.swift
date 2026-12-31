import Foundation
import Testing
@testable import NocthlyEditor

private func bullet(_ isDone: Bool? = nil) -> MarkdownLine.Kind { .item(.init(number: nil, isDone: isDone)) }
private func numbered(_ number: Int, _ isDone: Bool? = nil) -> MarkdownLine.Kind { .item(.init(number: number, isDone: isDone)) }

struct BlockScannerTests {
    @Test func everyKindOfLine() {
        let document = MarkdownDocument("""
        # Título
        ###### Seis
        #tag
        ####### sete

        texto
        - item
        * item
        + item
        1. um
        12) doze
        - [ ] fazer
        - [x] feito
        3. [X] feito
        ---
        * * *
        """)
        #expect(document.kinds == [
            .heading(1), .heading(6), .paragraph, .paragraph, .blank, .paragraph, bullet(), bullet(), bullet(), numbered(1),
            numbered(12), bullet(false), bullet(true), numbered(3, true), .divider, .divider,
        ])
    }

    @Test func markersNeedASpace() {
        #expect(MarkdownDocument("-item\n1.item\n-\n- [y] a\n- [ ]a").kinds == [.paragraph, .paragraph, .paragraph, bullet(), bullet()])
        #expect(MarkdownDocument("- [ ]").kinds == [bullet(false)])
        #expect(MarkdownDocument("- ").kinds == [bullet()])
    }

    @Test func positionsInsideALine() {
        let line = MarkdownDocument("a\n> >   - [ ] texto").lines[1]
        #expect(line.start == 2)
        #expect(line.quoteDepth == 2)
        #expect(line.quoteEnd == 4)
        #expect(line.markerStart == 6)
        #expect(line.contentStart == 12)
        #expect(line.indent == 2)
    }

    @Test func fencesTakeEverythingUntilTheyClose() {
        let document = MarkdownDocument("```swift\n# não é título\n- nem lista\n~~~\n````\nfim")
        #expect(document.kinds == [.fenceOpen, .code, .code, .code, .fenceClose, .paragraph])
        #expect(MarkdownDocument("~~~~\n```\n~~~\n~~~~").kinds == [.fenceOpen, .code, .code, .fenceClose])
        #expect(MarkdownDocument("```\nsem fim").kinds == [.fenceOpen, .code])
        #expect(MarkdownDocument("```inline``` aqui").kinds == [.paragraph])
    }

    @Test func aFenceEndsWithTheQuoteAroundIt() {
        let document = MarkdownDocument("> ```\n> código\nfora\n> ```\n> mais")
        #expect(document.kinds == [.fenceOpen, .code, .paragraph, .fenceOpen, .code])
        #expect(document.codeBlock(around: 1) == 0...1)
    }

    @Test func tablesNeedARuleWithTheSameColumns() {
        #expect(MarkdownDocument("| a | b |\n| - | :-: |\n| 1 | 2 |\n3 | 4\n\n| x |").kinds == [
            .tableHeader, .tableDelimiter, .tableRow, .tableRow, .blank, .paragraph,
        ])
        #expect(MarkdownDocument("| a | b |\n| - |").kinds == [.paragraph, .paragraph])
        #expect(MarkdownDocument("a \\| b\n- | -").kinds == [.paragraph, bullet()])
        #expect(MarkdownDocument("a | b\n--|--\n- fim").kinds == [.tableHeader, .tableDelimiter, bullet()])
    }

    @Test func writingStartsBelowALonelyTitle() {
        #expect(MarkdownDocument("# Ideias\n\n").startingCaret == 10)
        #expect(MarkdownDocument("# Ideias").startingCaret == 0)
        #expect(MarkdownDocument("# Ideias\n\ntexto\n").startingCaret == 0)
        #expect(MarkdownDocument("texto\n\n").startingCaret == 0)
        #expect(MarkdownDocument("").startingCaret == 0)
    }

    @Test func lineBreaksOfEveryKind() {
        let document = MarkdownDocument("a\r\nb\rc\nd\u{2029}e\n")
        #expect(document.lines.map(\.start) == [0, 3, 5, 7, 9, 11])
        #expect(document.lines.map(\.breakLength) == [2, 1, 1, 1, 1, 0])
        #expect(MarkdownDocument("").lines.count == 1)
        #expect(document.lineBreak == [13, 10])
    }

    @Test func linesOfASelection() {
        let document = MarkdownDocument("um\ndois\ntrês")
        #expect(document.lineIndices(in: 0..<3) == 0...0)
        #expect(document.lineIndices(in: 3..<3) == 1...1)
        #expect(document.lineIndices(in: 1..<9) == 0...2)
        #expect(document.lineIndex(at: 12) == 2)
    }
}

struct IncrementalScanTests {
    @Test func typingReadsOneLineAgain() {
        var document = MarkdownDocument(Array(repeating: "uma linha de texto com **negrito**", count: 3_000).joined(separator: "\n"))
        #expect(document.count > 100_000)
        let middle = document.lines[1_500].start + 5
        #expect(document.replace(middle..<middle, with: Array("x")) == 1_500..<1_501)
        #expect(document.replace(middle..<middle + 1, with: []) == 1_500..<1_501)
        #expect(document.replace(middle..<middle, with: Array("\n")).count == 2)
    }

    @Test func aFenceChangesWhatFollowsAndNoMore() {
        var document = MarkdownDocument("a\nb\nc\n```\nd\n```\ne")
        #expect(document.replace(0..<0, with: Array("```\n")) == 0..<8)
        #expect(document.kinds == [.fenceOpen, .code, .code, .code, .fenceClose, .paragraph, .fenceOpen, .code])
        #expect(document.replace(0..<4, with: []) == 0..<7)
        #expect(document == MarkdownDocument("a\nb\nc\n```\nd\n```\ne"))
    }

    @Test func theLineAboveARuleBecomesAHeader() {
        var document = MarkdownDocument("x\na | b\n--|-\nfim")
        #expect(document.replace(9..<10, with: Array("z")) == 1..<4)
        #expect(document.kinds == [.paragraph, .paragraph, .paragraph, .paragraph])
        #expect(document.replace(9..<10, with: Array("-")) == 1..<4)
        #expect(document.kinds == [.paragraph, .tableHeader, .tableDelimiter, .paragraph])
    }

    @Test func aLineFeedJoinsTheCarriageReturnBeforeIt() {
        var document = MarkdownDocument("a\rb")
        document.replace(2..<2, with: [10])
        #expect(document == MarkdownDocument("a\r\nb"))
        document.replace(1..<2, with: [])
        #expect(document == MarkdownDocument("a\nb"))
        document = MarkdownDocument("a\rx\nb")
        document.replace(2..<3, with: [])
        #expect(document == MarkdownDocument("a\r\nb"))
    }

    @Test(arguments: 0..<40)
    func randomEditsMatchReadingEverythingAgain(seed: Int) {
        var generator = SeededGenerator(seed: UInt64(seed + 1))
        let pieces = [
            "```", "```swift\n", "~~~", "\n", "\n\n", "\r\n", "\r", "> ", ">", "- ", "- [ ] ", "1. ", "# ", "|", "| a | b |\n", "|-|-|\n", "---",
            "*", "**", "_", "`", "[", "](", ")", "[[", "]]", "/* ", " */", "\"\"\"", "texto", " ", "\t", "👩‍👩‍👧", "e\u{301}", "ção", "\u{2029}", "\\",
        ]
        func piece() -> String { (0..<Int.random(in: 1...3, using: &generator)).map { _ in pieces.randomElement(using: &generator) ?? "" }.joined() }

        var document = MarkdownDocument((0..<30).map { _ in piece() }.joined())
        for _ in 0..<120 {
            let lower = Int.random(in: 0...document.count, using: &generator)
            let upper = min(document.count, lower + (Bool.random(using: &generator) ? 0 : Int.random(in: 0...12, using: &generator)))
            let new = Bool.random(using: &generator) || upper == lower ? Array(piece()) : []
            let before = document
            let dirty = document.replace(lower..<upper, with: new)
            let fresh = MarkdownDocument(units: document.units)
            #expect(document == fresh)
            // Lines reported as clean must really be the same, or they would keep an old style on screen.
            let delta = document.lines.count - before.lines.count
            for index in document.lines.indices where !dirty.contains(index) {
                let old = before.lines[index < dirty.lowerBound ? index : index - delta]
                #expect(old.kind == document.lines[index].kind && old.entry == document.lines[index].entry)
                #expect(before.units[old.start..<old.end] == document.units[document.lines[index].start..<document.lines[index].end])
            }
            if document != fresh { return }
        }
    }
}

struct UnitsTests {
    @Test func textIsTheSameAsTheStandardConversion() {
        var generator = SeededGenerator(seed: 11)
        let edges: [UInt16] = [0, 0x41, 0x7F, 0x80, 0x7FF, 0x800, 0xD7FF, 0xD800, 0xD83D, 0xDBFF, 0xDC00, 0xDC4D, 0xDFFF, 0xE000, 0xFFFD, 0xFFFF]
        for _ in 0..<500 {
            let units = (0..<Int.random(in: 0...12, using: &generator)).map { _ in edges.randomElement(using: &generator) ?? 0 }
            #expect(units.string == String(decoding: units, as: UTF16.self))
        }
        for text in ["", "ação", "👩‍👩‍👧 e\u{301} 🇧🇷", "a\r\nb"] {
            let units = Array(text.utf16)
            #expect(units.string == text)
            #expect(units.string(0..<units.count).unicodeScalars.elementsEqual(text.unicodeScalars))
        }
        #expect(Array("ação".utf16).string(1..<3) == "çã")
    }

    @Test func findsTheLinesThatShowAPicture() {
        let document = MarkdownDocument("Oi!\n![a](Fotos/um%20dois.png)\n```\n![](b.png)\n```\n[c](d) !\n- ![](e.png)")
        #expect(document.pictures.map(\.line) == [1, 6])
        #expect(document.pictures.map(\.path) == ["Fotos/um dois.png", "e.png"])
    }
}
