import Foundation
import Testing
@testable import NocthlyEditor

/// The words of each span, e.g. "bold:palavra".
private func spans(_ text: String) -> [String] {
    let units = Array(text.utf16)
    return InlineScanner.scan(units, 0..<units.count).spans.map { "\($0.format):\(units.string($0.content))" }
}

private func links(_ text: String) -> [String] {
    let units = Array(text.utf16)
    return InlineScanner.scan(units, 0..<units.count).links.map { link in
        switch link.target {
        case .web(let range): "web:\(units.string(link.label)):\(units.string(range))"
        case .note(let range): "note:\(units.string(range))"
        case .image(let range): "image:\(units.string(link.label)):\(units.string(range))"
        }
    }
}

struct InlineScannerTests {
    @Test func emphasis() {
        #expect(spans("a **b** *c* _d_ __e__ ~~f~~ `g`") == ["bold:b", "italic:c", "italic:d", "bold:e", "strikethrough:f", "code:g"])
        #expect(spans("***a***") == ["italic:**a**", "bold:a"])
        #expect(spans("**a *b* c**") == ["bold:a *b* c", "italic:b"])
        #expect(spans("*a **b***") == ["italic:a **b**", "bold:b"])
    }

    @Test func whatIsNotEmphasis() {
        #expect(spans("2 * 3 * 4, a ** b ** c, snake_case_name, ~um~") == [])
        #expect(spans("** a**") == [])
        #expect(spans("\\*a\\* \\`b\\`") == [])
        #expect(spans("**a") == [])
        #expect(spans("****") == [])
    }

    @Test func emphasisInsideAWord() {
        #expect(spans("im**port**ante") == ["bold:port"])
        #expect(spans("im__port__ante") == [])
    }

    @Test func codeIsLiteral() {
        #expect(spans("`a **b**` **c**") == ["code:a **b**", "bold:c"])
        #expect(spans("``a ` b`` `c") == ["code:a ` b"])
        #expect(spans("**a `b** c`") == ["code:b** c"])
    }

    @Test func emojiAndAccents() {
        #expect(spans("👩‍👩‍👧 **e\u{301} 🇧🇷** ção") == ["bold:e\u{301} 🇧🇷"])
        #expect(spans("**ação**é") == ["bold:ação"])
    }

    @Test func linksAndImages() {
        #expect(links("[a](https://x.com) ![b](Attachments/c.png) [[Nota]] [d](<e f> \"t\")") == [
            "web:a:https://x.com", "image:b:Attachments/c.png", "note:Nota", "web:d:e f",
        ])
        #expect(links("[a](https://pt.wikipedia.org/wiki/A_(b)) fim") == ["web:a:https://pt.wikipedia.org/wiki/A_(b)"])
        #expect(links("[a] (b) [c](d e) [[]] [[a]") == [])
        #expect(spans("[**a**](b)") == ["bold:a"])
        #expect(spans("*[a*](b)") == [])
    }

    @Test func bareAddresses() {
        #expect(links("veja https://x.com/a_b_c, ou (http://y.com/z).") == [
            "web:https://x.com/a_b_c:https://x.com/a_b_c", "web:http://y.com/z:http://y.com/z",
        ])
        #expect(spans("https://x.com/a_b_c_d") == [])
        #expect(links("<https://x.com> <b>") == ["web:https://x.com:https://x.com"])
        #expect(links("https:// xhttps://a.b") == [])
        #expect(links("[https://x.com](https://x.com)") == ["web:https://x.com:https://x.com"])
    }

    @Test func anImageInsideALinkIsKept() {
        #expect(links("[![a](b.png)](https://c.com)") == ["web:![a](b.png):https://c.com", "image:a:b.png"])
    }

    /// Text made only of openers is where a careless scanner takes quadratic time.
    @Test(arguments: ["*a ", "_a ", "[", "[[", "`", "``a`", "](", "![", "<h", "**a*", "\\", "(", "https://a](", "~~a"])
    func hostileLinesStayFast(_ piece: String) {
        let units = Array(String(repeating: piece, count: 50_000 / piece.utf16.count).utf16)
        let start = ContinuousClock.now
        _ = InlineScanner.scan(units, 0..<units.count)
        #expect(ContinuousClock.now - start < .seconds(5))
    }
}

struct LineStyleTests {
    private func styles(_ text: String, line: Int = 0) -> [String] {
        let document = MarkdownDocument(text)
        return LineStyle.make(for: line, in: document).runs.map { run in
            let names: [(TextStyle, String)] = [
                (.bold, "bold"), (.italic, "italic"), (.strikethrough, "strike"), (.code, "code"), (.syntax, "syntax"), (.link, "link"),
                (.address, "address"), (.hidden, "hidden"), (.number, "number"), (.done, "done"), (.codeKeyword, "keyword"),
                (.codeString, "string"), (.codeComment, "comment"), (.codeNumber, "digits"), (.codeType, "type"),
            ]
            return document.units.string(run.range) + "=" + names.filter { run.style.contains($0.0) }.map(\.1).joined(separator: "+")
        }
    }

    @Test func syntaxIsDimmedAndWordsAreStyled() {
        #expect(styles("## Oi **b**") == ["## =syntax", "**=syntax", "b=bold", "**=syntax"])
        #expect(styles("[a](https://b.c)") == ["[=syntax", "a=link", "](=syntax", "https://b.c=syntax+address", ")=syntax"])
        #expect(styles("[[Nota]]") == ["[[=syntax", "Nota=link", "]]=syntax"])
    }

    /// At rest the marks take no room, so a link always leaves something to see and to click.
    @Test func aLinkWithoutWordsShowsItsAddress() {
        #expect(styles("[](https://b.c)") == ["[](=syntax", "https://b.c=link", ")=syntax"])
        #expect(styles("[]()") == ["[]()=link"])
        #expect(styles("![]()") == ["![]()=link"])
        #expect(styles("![](a.png)") == ["![](=syntax", "a.png=syntax+address", ")=syntax"])
    }

    @Test func markersDrawnAsShapesAreHidden() {
        #expect(styles("> - [x] ok") == ["> - [x] =hidden", "ok=done"])
        #expect(styles("2. a") == ["2. =number"])
        #expect(styles("1. [ ] a") == ["1. =number", "[ ] =hidden+number"])
    }

    @Test func codeKeepsItsColoursAcrossLines() {
        let text = "```swift\nlet a = 1 /* um\ndois */ \"x\"\n```"
        #expect(styles(text, line: 1) == ["let=keyword", "1=digits", "/* um=comment"])
        #expect(styles(text, line: 2) == ["dois */=comment", "\"x\"=string"])
        #expect(styles("```\nlet a\n```", line: 1) == [])
        #expect(styles("```python\n# oi\n'''a\nb''' None", line: 3) == ["b'''=string", "None=keyword"])
    }

    @Test func overlappingStylesAddUp() {
        #expect(styles("**a *b* c**") == ["**=syntax", "a =bold", "*=bold+syntax", "b=bold+italic", "*=bold+syntax", " c=bold", "**=syntax"])
    }

    @Test func whatALinkOpens() throws {
        let document = MarkdownDocument("[a](example.com) [[ Nota ]] [b](mailto:x@y.z)\n```\n[[c]]")
        let first = try #require(document.link(at: 1))
        #expect(document.target(of: first) == .web(try #require(URL(string: "https://example.com"))))
        let second = try #require(document.link(at: 20))
        #expect(document.target(of: second) == .note(title: "Nota"))
        #expect(document.link(at: 16) == nil)
        #expect(document.link(at: document.count - 3) == nil)
    }

    @Test func imagePaths() {
        let document = MarkdownDocument("![](Attachments/a%20b.png) ![](c.png)")
        #expect(LineStyle.imagePath(of: LineStyle.make(for: 0, in: document).links, in: document.units) == "Attachments/a b.png")
    }
}

struct TableLayoutTests {
    private func layout(_ text: String, gap: CGFloat = 0, limit: CGFloat = 1_000) -> (columns: TableLayout.Columns?, paddings: [[TableLayout.Padding]]) {
        let document = MarkdownDocument(text)
        let rows = 0...document.lines.count - 1
        guard let columns = TableLayout.columns(of: rows, in: document, gap: gap, width: { CGFloat($0.count) }), columns.fits(in: limit)
        else { return (nil, []) }
        return (columns, rows.map { TableLayout.paddings(ofLine: $0, in: document, columns: columns) { CGFloat($0.count) } })
    }

    @Test func columnsLineUpWhateverTheirAlignment() throws {
        let text = "| nome | n |\n|:-|-:|\n| a | 100 |\n|||"
        let document = MarkdownDocument(text)
        let (_, paddings) = layout(text)
        let widths = document.lines.enumerated().map { index, line in
            TableRow.cells(in: document.units, line.content).reduce(0) { $0 + CGFloat($1.count) } + paddings[index].reduce(0) { $0 + $1.width }
        }
        #expect(Set(widths) == [11])
        // Numbers on the right are pushed by the pipe before them.
        #expect(paddings[0].last?.position == 7)
    }

    @Test func aTableThatDoesNotFitHasNoColumns() {
        #expect(layout("| nome | n |\n|:-|-:|", limit: 5).columns == nil)
        #expect(layout("| nome | n |\n|:-|-:|", gap: 4, limit: 10).columns == nil)
    }

    @Test func theRuleUnderTheHeadTakesNoRoomAndTheGapGoesBetweenColumns() {
        #expect(layout("|a|b|\n|----------|-|", gap: 4).columns?.widths == [5, 1])
    }

    @Test func aRowThatShowsItsMarkdownIsNotCut() {
        let document = MarkdownDocument("|**a**|b|\n|-|-|")
        let columns = TableLayout.Columns(widths: [1, 3], alignments: [.leading, .leading])
        let paddings = TableLayout.paddings(ofLine: 0, in: document, columns: columns) { CGFloat($0.count) }
        #expect(paddings == [.init(position: 7, width: 2)])
    }
}
