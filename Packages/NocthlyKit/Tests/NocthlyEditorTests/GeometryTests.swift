import Foundation
import Testing
@testable import NocthlyEditor

struct LineMetricsTests {
    /// Every character is 5 points wide.
    private func metrics(_ text: String, line: Int = 0) -> LineMetrics {
        let document = MarkdownDocument(text)
        return LineMetrics.make(for: document.lines[line], in: document.units, fontSize: 10) { CGFloat($0.count * 5) }
    }

    @Test func textOfEveryListStartsAtTheSamePlace() {
        let two = LineMetrics.column(10) * 2
        #expect(metrics("- a").hang == two)
        #expect(metrics("- [ ] a").hang == two)
        #expect(metrics("1. a").hang == 15)
        #expect(metrics("- a").stretches == [.init(range: 0..<2, width: two)])
    }

    @Test func wideNumbersTakeWhatTheyNeed() {
        #expect(metrics("1234. a").hang == 30)
        let task = metrics("1. [x] a")
        #expect(task.box == 15)
        #expect(task.stretches.map(\.range) == [0..<3, 3..<7])
    }

    @Test func nestedTextLinesUpWithItsItem() {
        let parent = metrics("- a\n  continua").hang
        #expect(metrics("- a\n  continua", line: 1).hang == parent)
        #expect(metrics("- a\n  - b", line: 1).marker == parent)
    }

    @Test func quotes() {
        let nested = metrics("> > - a")
        #expect(nested.quoteBars == [0, 16])
        #expect(nested.marker == 32)
        #expect(metrics("> ```\n> x", line: 1).hang == 16)
    }

    @Test func tabsAreLeftToTheTabStops() {
        let tab = metrics("- a\n\t- b", line: 1)
        #expect(tab.marker == LineMetrics.column(10) * 4)
        #expect(tab.stretches.map(\.range) == [5..<7])
    }

    @Test func textFarToTheRightIsLeftAsTyped() {
        let far = metrics(String(repeating: " ", count: 40) + "a")
        #expect(far.hang == 0 && far.stretches.isEmpty)
        #expect(metrics("").stretches.isEmpty)
        #expect(metrics("    | a |\n|-|").stretches.isEmpty)
    }
}

struct PopupPlacementTests {
    private let bounds = CGSize(width: 400, height: 300)

    private func place(_ width: CGFloat, _ height: CGFloat, x: CGFloat, y: CGFloat) -> PopupPlacement {
        PopupPlacement(size: CGSize(width: width, height: height), anchor: CGRect(x: x, y: y, width: 8, height: 20), bounds: bounds)
    }

    @Test func belowWhenItFitsAndAboveOtherwise() {
        #expect(place(200, 100, x: 40, y: 20).frame == CGRect(x: 40, y: 46, width: 200, height: 100))
        let above = place(200, 100, x: 40, y: 250)
        #expect(above.isAbove && above.frame == CGRect(x: 40, y: 144, width: 200, height: 100))
    }

    @Test(arguments: [(0, 0), (390, 0), (0, 290), (390, 290), (200, 150), (-30, -10)])
    func neverLeavesTheEditor(x: Int, y: Int) {
        for size in [CGSize(width: 200, height: 100), CGSize(width: 900, height: 900)] {
            let frame = place(size.width, size.height, x: CGFloat(x), y: CGFloat(y)).frame
            #expect(CGRect(origin: .zero, size: bounds).contains(frame))
        }
    }

    @Test func aTinyEditorGivesAnEmptyFrameAndNotACrash() {
        let placement = PopupPlacement(size: CGSize(width: 200, height: 100), anchor: .zero, bounds: CGSize(width: 10, height: 10))
        #expect(placement.frame.height == 0 && placement.frame.width == 0)
    }
}

struct PopupRowTests {
    /// Without room for the date beside it, the longest name was cut in a list that could be wider.
    @Test func aRowHasRoomForWhatIsBesideTheName() {
        let alone = PopupRow.width(title: 160, hint: nil)
        #expect(alone == CGFloat(30 + 16 + 10 + 160 + 10 + 8))
        #expect(PopupRow.width(title: 160, hint: 50) == alone + 10 + 50)
    }
}

struct StripPlacementTests {
    private let bounds = CGSize(width: 400, height: 300)
    private let strip = CGSize(width: 200, height: 36)

    @Test func goesOverTheTextAndBelowItNearTheTop() {
        let middle = StripPlacement.origin(of: strip, anchor: CGRect(x: 150, y: 100, width: 40, height: 20), in: bounds)
        #expect(middle == CGPoint(x: 70, y: 58))
        let top = StripPlacement.origin(of: strip, anchor: CGRect(x: 150, y: 10, width: 40, height: 20), in: bounds)
        #expect(top.y == 36)
    }

    @Test func oneThatWaitsForTheTextGoesBelowIt() {
        let frame = CGRect(x: 150, y: 100, width: 40, height: 20)
        #expect(StripPlacement.origin(of: strip, anchor: frame, in: bounds, prefersBelow: true) == CGPoint(x: 70, y: 126))
        let bottom = CGRect(x: 150, y: 250, width: 40, height: 20)
        #expect(StripPlacement.origin(of: strip, anchor: bottom, in: bounds, prefersBelow: true).y == 208)
    }

    @Test func theWholeTextHasItsStripAtTheBottom() {
        #expect(StripPlacement.origin(of: strip, anchor: nil, in: bounds) == CGPoint(x: 100, y: 256))
    }

    @Test(arguments: [CGRect(x: -50, y: -400, width: 9_000, height: 9_000), CGRect(x: 390, y: 290, width: 5, height: 20), .zero])
    func neverLeavesTheEditor(anchor: CGRect) {
        for size in [strip, CGSize(width: 390, height: 280)] {
            let frame = CGRect(origin: StripPlacement.origin(of: size, anchor: anchor, in: bounds), size: size)
            #expect(CGRect(origin: .zero, size: bounds).contains(frame))
        }
    }

    @Test func aTinyEditorIsNotACrash() {
        #expect(StripPlacement.origin(of: strip, anchor: nil, in: CGSize(width: 10, height: 10)) == .zero)
    }
}

struct TextRowsTests {
    @Test func oneLineIsOneRectangle() {
        let rects = TextRows.rects(
            first: CGRect(x: 20, y: 0, width: 8, height: 20), last: CGRect(x: 80, y: 0, width: 8, height: 20), width: 300
        )
        #expect(rects == [CGRect(x: 20, y: 0, width: 68, height: 20)])
    }

    @Test func manyLinesFollowTheText() {
        let first = CGRect(x: 100, y: 0, width: 8, height: 20)
        #expect(TextRows.rects(first: first, last: CGRect(x: 40, y: 20, width: 10, height: 20), width: 300) == [
            CGRect(x: 100, y: 0, width: 200, height: 20), CGRect(x: 0, y: 20, width: 50, height: 20),
        ])
        #expect(TextRows.rects(first: first, last: CGRect(x: 40, y: 60, width: 10, height: 20), width: 300).count == 3)
    }

    /// Or a band would cross the whole width, under words that have nothing to do with it.
    @Test func theSpaceBetweenTwoLinesBelongsToTheFirst() {
        let rects = TextRows.rects(
            first: CGRect(x: 100, y: 0, width: 8, height: 19), last: CGRect(x: 40, y: 24, width: 10, height: 19), width: 300
        )
        #expect(rects == [CGRect(x: 100, y: 0, width: 200, height: 24), CGRect(x: 0, y: 24, width: 50, height: 19)])
    }

    @Test func rowsReachIntoWiderNeighbours() {
        let first = CGRect(x: 100, y: 0, width: 200, height: 20), middle = CGRect(x: 0, y: 20, width: 300, height: 40)
        let last = CGRect(x: 0, y: 60, width: 50, height: 20)
        #expect(TextRows.joined([first, middle, last], overlap: 4) == [
            CGRect(x: 100, y: 0, width: 200, height: 24), middle, CGRect(x: 0, y: 56, width: 50, height: 24),
        ])
        // These two only share an edge, and growing would show.
        let start = CGRect(x: 0, y: 20, width: 50, height: 20)
        #expect(TextRows.joined([first, start], overlap: 4) == [first, start])
    }
}

struct WholeWordsTests {
    private func words(_ text: String, _ part: String) throws -> String {
        let units = Array(text.utf16), found = (text as NSString).range(of: part)
        try #require(found.location != NSNotFound)
        return units.string(units.wholeWords(Range(found)))
    }

    @Test func aChangeIsShownFromTheStartOfItsWord() throws {
        #expect(try words("Oi, pessoal. Vamos", ", pessoal. Va") == "Oi, pessoal. Vamos")
        #expect(try words("a\n\n## Resumo\n- b\n", "\n\n## Resumo\n- b\n") == "## Resumo\n- b")
        #expect(try words("um dois", "dois") == "dois")
        #expect(try words("a  b", "  ") == "  ")
    }
}

struct EditorGeometryTests {
    @Test func picturesFitTheTextAndAreNeverEnlarged() {
        #expect(PictureSize.fit(CGSize(width: 100, height: 50), width: 600) == CGSize(width: 100, height: 50))
        #expect(PictureSize.fit(CGSize(width: 4_800, height: 1_000), width: 600) == CGSize(width: 480, height: 100))
        #expect(PictureSize.fit(CGSize(width: 1_000, height: 2_800), width: 600) == CGSize(width: 100, height: 280))
        #expect(PictureSize.fit(CGSize(width: 1_000, height: 500), width: 200) == CGSize(width: 200, height: 100))
        #expect(PictureSize.fit(.zero, width: 200) == PictureSize.missing)
        #expect(PictureSize.fit(CGSize(width: 9_000, height: 3), width: 200).height == 1)
    }

    @Test func scrollEdgesFade() {
        let top = ScrollExtent(offset: 0, content: 1_000, container: 500)
        #expect(top.topFade(length: 20) == 0 && top.bottomFade(length: 20) == 1)
        let end = ScrollExtent(offset: 500, content: 1_000, container: 500)
        #expect(end.topFade(length: 20) == 1 && end.bottomFade(length: 20) == 0)
        #expect(end.thumb.map { $0.position + $0.length } == 500)
        #expect(ScrollExtent(offset: 0, content: 300, container: 500).thumb == nil)
    }

    @Test func aClickOpensALinkUnlessSomeoneIsWritingThere() {
        #expect(LinkClick.opens(isCommand: true, isEditable: true, caretLine: 3, line: 3))
        #expect(LinkClick.opens(isCommand: false, isEditable: true, caretLine: 2, line: 3))
        #expect(LinkClick.opens(isCommand: false, isEditable: true, caretLine: nil, line: 3))
        #expect(LinkClick.opens(isCommand: false, isEditable: false, caretLine: 3, line: 3))
        #expect(!LinkClick.opens(isCommand: false, isEditable: true, caretLine: 3, line: 3))
    }
}

/// Characters that an accent key has already put in the text.
struct ComposedCharacterTests {
    private func complete(_ text: String, _ marked: String) -> String? {
        edited(marked) { TypingRules.complete(text, in: $0, caret: $1.lowerBound) }
    }

    @Test func pairsWorkWithAccentKeys() {
        #expect(complete("\"", "ele disse \"^") == "ele disse \"^\"")
        #expect(complete("`", "`^") == "`^`")
        #expect(complete("\"", "\"oi\"^\"") == "\"oi\"^")
        #expect(complete("`", "```^") == "```^\n```")
        #expect(complete("é", "é^") == nil)
        #expect(complete("ão", "ão^") == nil)
        #expect(complete("abc", "^") == nil)
    }

    @Test func returnIsNeverAPair() {
        #expect(edited("(^\n)") { TypingRules.insert("\n", in: $0, selection: $1) } == nil)
        #expect(edited("‹a›") { TypingRules.insert("\n", in: $0, selection: $1) } == nil)
    }
}

struct FinderRangeTests {
    @Test func matchesOfALine() {
        var finder = TextFinder()
        finder.search("a", in: "a\nba\n\naa", from: 0)
        #expect(finder.matches(in: 0..<2) == [0..<1])
        #expect(finder.matches(in: 2..<5) == [3..<4])
        #expect(finder.matches(in: 5..<6).isEmpty)
        #expect(finder.matches(in: 6..<8).count == 2)
        #expect(finder.span == 0..<8)
        finder.clear()
        #expect(finder.span == nil && finder.currentMatch == nil && finder.matches(in: 0..<9).isEmpty)
    }
}

struct TypingSpeedTests {
    /// The work of one key in a very long note: reading the line again, styling it and handing the text over. The target of the release build
    /// is 4 ms; unoptimised code and busy machines get far more room.
    @Test func oneKeyInALongNote() {
        let paragraph = "Um parágrafo com **negrito**, *itálico*, `código`, [link](https://example.com) e [[Nota]].\n- [ ] tarefa\n\n"
        var document = MarkdownDocument(String(repeating: paragraph, count: 100_000 / paragraph.utf16.count + 1))
        #expect(document.count >= 100_000)
        let caret = document.lines[document.lines.count / 2].start
        let start = ContinuousClock.now
        for _ in 0..<100 {
            let lines = document.replace(caret..<caret, with: Array("x".utf16))
            for index in lines { _ = LineStyle.make(for: index, in: document) }
            _ = EditorFormats(document, selection: caret..<caret)
            _ = document.text
        }
        let each = (ContinuousClock.now - start) / 100
        print("one key in \(document.count) characters: \(each)")
        #expect(each < .milliseconds(40))
    }
}
