import Foundation
import Testing
@testable import NocthlyDesign

private func text(_ runs: MarkdownRun...) -> MarkdownText { MarkdownText(runs: runs) }
private func plain(_ string: String) -> MarkdownText { text(MarkdownRun(text: string)) }

struct MarkdownParserTests {
    @Test func headingsAndParagraphs() {
        #expect(MarkdownParser.blocks(from: "# One\n\n### Two\n\nBody\nsame line") == [
            .heading(level: 1, plain("One")), .heading(level: 3, plain("Two")), .paragraph(plain("Body same line")),
        ])
    }

    @Test func inlineStylesNest() throws {
        let blocks = MarkdownParser.blocks(from: "a **b *c*** ~~d~~ `e`  \nf")
        #expect(blocks == [.paragraph(text(
            .init(text: "a "), .init(text: "b ", style: .bold), .init(text: "c", style: [.bold, .italic]), .init(text: " "),
            .init(text: "d", style: .strikethrough), .init(text: " "), .init(text: "e", style: .code), .init(text: "\nf")
        ))])
    }

    @Test func quotesAndDashesStayAsWritten() {
        #expect(MarkdownParser.blocks(from: "\"a\" -- b...") == [.paragraph(plain("\"a\" -- b..."))])
    }

    @Test func listsWithTasksAndNesting() {
        #expect(MarkdownParser.blocks(from: "- [x] done\n- [ ] open\n  - inner\n- plain") == [.list(MarkdownList(start: nil, items: [
            .init(isChecked: true, blocks: [.paragraph(plain("done"))]),
            .init(isChecked: false, blocks: [
                .paragraph(plain("open")), .list(MarkdownList(start: nil, items: [.init(blocks: [.paragraph(plain("inner"))])])),
            ]),
            .init(isChecked: nil, blocks: [.paragraph(plain("plain"))]),
        ]))])
        #expect(MarkdownParser.blocks(from: "3. a\n4. b") == [.list(MarkdownList(start: 3, items: [
            .init(blocks: [.paragraph(plain("a"))]), .init(blocks: [.paragraph(plain("b"))]),
        ]))])
    }

    @Test func codeKeepsItsTextAndLanguage() {
        #expect(MarkdownParser.blocks(from: "```swift title=x\nlet a = 1\n\nb\n```") == [.code(language: "swift", "let a = 1\n\nb")])
        // A block that is still being written.
        #expect(MarkdownParser.blocks(from: "```\nhalf") == [.code(language: nil, "half")])
    }

    @Test func quotesAndRules() {
        #expect(MarkdownParser.blocks(from: "> a\n>\n> - b\n\n---") == [
            .quote([.paragraph(plain("a")), .list(MarkdownList(start: nil, items: [.init(blocks: [.paragraph(plain("b"))])]))]), .rule,
        ])
    }

    @Test func tablesHaveTheSameCellsInEveryRow() throws {
        let blocks = MarkdownParser.blocks(from: "| A | B | C |\n|:-:|--:|---|\n| 1 | **2** |\n| x | y | z | w |")
        guard case .table(let table) = blocks.first else { Issue.record("no table: \(blocks)"); return }
        #expect(table.alignments == [.center, .trailing, .leading])
        #expect(table.header.map(\.plain) == ["A", "B", "C"])
        #expect(table.rows.map { $0.map(\.plain) } == [["1", "2", ""], ["x", "y", "z"]])
        #expect(table.rows[0][1].runs.first?.style == .bold)
    }

    @Test func linksKeepOnlySafeAddresses() {
        #expect(MarkdownParser.blocks(from: "[ok](https://example.com) [bad](javascript:alert(1)) [file](file:///etc/passwd)") == [
            .paragraph(text(.init(text: "ok", link: URL(string: "https://example.com")), .init(text: " bad file"))),
        ])
    }

    @Test func bareAddressesBecomeLinks() {
        let url = URL(string: "https://example.com/a_(b)")
        #expect(MarkdownParser.blocks(from: "see https://example.com/a_(b), ok") == [
            .paragraph(text(.init(text: "see "), .init(text: "https://example.com/a_(b)", link: url), .init(text: ", ok"))),
        ])
    }

    @Test func imagesAreNeverLoaded() {
        let url = URL(string: "https://example.com/p.png?secret=1")
        #expect(MarkdownParser.blocks(from: "![Chart](https://example.com/p.png?secret=1)") == [.image(alt: "Chart", url: url)])
        #expect(MarkdownParser.blocks(from: "![x](data:image/png;base64,AAAA)") == [.image(alt: "x", url: nil)])
        #expect(MarkdownParser.blocks(from: "a ![b](https://example.com/p.png?secret=1)") == [
            .paragraph(text(.init(text: "a "), .init(text: "b", link: url))),
        ])
    }

    @Test func htmlIsShownAsText() {
        #expect(MarkdownParser.blocks(from: "<script>x</script>") == [.paragraph(plain("<script>x</script>"))])
        #expect(MarkdownParser.blocks(from: "a<br>b") == [.paragraph(plain("a\nb"))])
    }

    @Test func emptyText() {
        #expect(MarkdownParser.blocks(from: "").isEmpty)
        #expect(MarkdownParser.blocks(from: " \n\n ").isEmpty)
    }

    @Test func deepNestingIsFlattened() {
        func depth(_ blocks: [MarkdownBlock]) -> Int {
            1 + (blocks.map { if case .quote(let inner) = $0 { depth(inner) } else { 0 } }.max() ?? 0)
        }
        let blocks = MarkdownParser.blocks(from: String(repeating: "> ", count: 60) + "deep")
        #expect(depth(blocks) < 12)
    }
}

struct MarkdownStreamingTests {
    static let documents = [
        "# Title\n\nFirst *paragraph* with **bold**\nand more.\n\n- one\n- two\n\n  still two\n\n1. a\n2. b\n\n```swift\nlet a = [1]\n\nlet b = 2\n```\n\nEnd.",
        "para\n#tag is not a heading\n\npara\n***bold italic*** goes on\n\n- a\n***b*** lazy\n\n1. a\n\n2. b\n\n10. c",
        "Text before\n| A | B |\n|---|---|\n| 1 | 2 |\n| 3 | 4 |\n\nTitle\n===\n\nOther\n---\n> quote\ncontinues\n\n---\nend",
        "See [docs] and [more][x].\n\nMiddle.\n\n[docs]: https://example.com/docs\n[x]: https://example.com/x\n\nAgain [docs].",
        "Olá, ação! 👋🏽 café\r\n\r\nSegunda linha\r\n- item é\r\n- 日本語\r\n\r\n```\r\ncódigo\r\n```\r\nfim",
        "<div>\nhtml\n</div>\n\nafter\n\n    indented\n\n    more\n\nlast ![i](https://example.com/i.png)",
        "```python\nx[1]: int = 2\n```\n\nafter code\n\n- x\n\n\n- y\n\nend",
    ]

    /// The point of the cache: the same result as reading everything again, at every step of the stream.
    @Test(arguments: documents)
    func everyPrefixMatchesAFullParse(_ document: String) {
        for size in [1, 3, 7] {
            var parser = MarkdownParser()
            var shown = ""
            var rest = Substring(document)
            while !rest.isEmpty {
                shown += rest.prefix(size)
                rest = rest.dropFirst(size)
                #expect(parser.update(shown) == MarkdownParser.blocks(from: shown), "after \(shown.debugDescription)")
            }
        }
    }

    @Test func readsOnlyTheLastBlockAgain() {
        var parser = MarkdownParser()
        let long = (0..<200).map { "Paragraph number \($0) with some words." }.joined(separator: "\n\n")
        parser.update(long)
        #expect(parser.lastParsedBytes == long.utf8.count)
        parser.update(long + " More")
        #expect(parser.lastParsedBytes < 100)
        #expect(parser.blocks.count == 200)
    }

    @Test func aRewrittenTextIsReadWhole() {
        var parser = MarkdownParser()
        parser.update("one\n\ntwo\n\nthree")
        #expect(parser.update("one\n\n2") == MarkdownParser.blocks(from: "one\n\n2"))
        #expect(parser.update("other\n\ntext\n\nentirely") == MarkdownParser.blocks(from: "other\n\ntext\n\nentirely"))
        #expect(parser.update("").isEmpty)
    }
}

struct LinkPolicyTests {
    @Test(arguments: ["https://a.com", "HTTP://a.com", "mailto:a@b.com"])
    func allowsWebAndMail(_ address: String) throws {
        #expect(LinkPolicy.allows(try #require(URL(string: address))))
    }

    @Test(arguments: ["file:///etc/hosts", "javascript:alert(1)", "x-apple.systempreferences:a", "nocthly://delete", "relative/path"])
    func refusesTheRest(_ address: String) throws {
        #expect(!LinkPolicy.allows(try #require(URL(string: address))))
    }

    @Test func splitsTextAroundAddresses() {
        func parts(_ text: String) -> [String] { LinkPolicy.split(text).map { $0.link == nil ? $0.text : "<\($0.text)>" } }
        #expect(parts("no links") == ["no links"])
        #expect(parts("(https://a.com/x).") == ["(", "<https://a.com/x>", ")."])
        #expect(parts("https://a.com http://b.com!") == ["<https://a.com>", " ", "<http://b.com>", "!"])
        #expect(parts("just https:// here") == ["just https:// here"])
        #expect(parts("custom://thing") == ["custom://thing"])
    }
}

struct CodeHighlighterTests {
    private func kinds(_ code: String, _ language: String?) -> [String: CodeHighlighter.Kind] {
        Dictionary(CodeHighlighter.tokens(in: code, language: language).map { ($0.text, $0.kind) }, uniquingKeysWith: { first, _ in first })
    }

    @Test(arguments: ["swift", "python", "bash", "json", "sql", "html", nil, "klingon"])
    func neverChangesTheText(_ language: String?) {
        let code = "let a = \"x\\\"y\" // c\n# não\n'''\n/* open\n-- 12.5 <!-- `z` 👋🏽\n\"unfinished"
        #expect(CodeHighlighter.tokens(in: code, language: language).map(\.text).joined() == code)
        #expect(CodeHighlighter.tokens(in: "", language: language).isEmpty)
    }

    @Test func swift() {
        let found = kinds("@State func run(_ x: Int) { return \"a\" + 12 } // done", "swift")
        #expect(found["@State"] == .keyword)
        #expect(found["func"] == .keyword)
        #expect(found["Int"] == .type)
        #expect(found["\"a\""] == .string)
        #expect(found["12"] == .number)
        #expect(found["// done"] == .comment)
    }

    @Test func otherLanguages() {
        #expect(kinds("x = 1 # note", "py")["# note"] == .comment)
        #expect(kinds("echo $# '#no'", "sh")["'#no'"] == .string)
        #expect(kinds("SELECT a -- why", "sql")["SELECT"] == .keyword)
        #expect(kinds("a // b", "python")["// b"] == nil)
        #expect(kinds("{\"a\": true}", "json")["true"] == .keyword)
        #expect(kinds("/* a\nb */ c", "js")["/* a\nb */"] == .comment)
    }

    @Test func aStringEndsWithItsLine() {
        #expect(kinds("\"open\nlet a", "swift")["let"] == .keyword)
    }

    @Test func hugeCodeStaysPlain() {
        let code = String(repeating: "let a = 1\n", count: 3000)
        #expect(CodeHighlighter.tokens(in: code, language: "swift").count == 1)
    }
}
