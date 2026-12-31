import NocthlyCore
import Testing
@testable import NocthlyStore

struct TextTests {
    @Test(arguments: [
        ("# Título\ncorpo", "Título", "corpo"),
        ("\n\n- [x] Feito\n- [ ] A fazer\n1. Um", "Feito", "A fazer 1. Um"),
        ("> > citação\n---\nfim", "citação", "fim"),
        ("**Negrito** e *itálico*, _sim_ ~~não~~ `código`", "Negrito e itálico, sim não código", ""),
        ("snake_case 2 * 3 5*3 #tag a | b", "snake_case 2 * 3 5*3 #tag a | b", ""),
        ("Ver [Plano (v2)](https://a.com/b_(c) \"Título\")!", "Ver Plano (v2)!", ""),
        ("![Foto](Attachments/a.png) [[Outra nota|apelido]] [[Nota]]", "Foto apelido Nota", ""),
        ("<https://a.com> a < b [x] [não fechado", "https://a.com a < b [x] [não fechado", ""),
        ("```swift\nlet a_b = \"*x*\"\n```\nfim", "let a_b = \"*x*\"", "fim"),
        ("| A | B |\n|---|---|\n| 1 | 2 |", "A   B", "1   2"),
        ("1\\. \\*literal\\*\r\nsegunda", "1. *literal*", "segunda"),
        ("", "", ""), ("#", "", ""), ("***", "", ""), ("\\", "\\", ""), ("a*", "a", ""), ("日本語 **太字**", "日本語 太字", ""),
    ] as [(String, String, String)])
    func plainText(markdown: String, title: String, text: String) {
        let plain = PlainText(markdown: markdown)
        #expect(plain.title == title)
        #expect(plain.text == text)
    }

    @Test func hostileBracketsAreQuickAndDoNotExhaustTheStack() {
        let many = 100_000
        for text in [
            String(repeating: "[", count: many) + "x" + String(repeating: "]", count: many),
            String(repeating: "[", count: many), String(repeating: "[a](", count: many), String(repeating: "<", count: many),
        ] {
            let time = ContinuousClock().measure { _ = PlainText(markdown: text) }
            #expect(time < .seconds(4), "\(text.prefix(4))")
        }
        #expect(PlainText(markdown: "[![foto](Attachments/a.png)](https://a.com)").links == ["Attachments/a.png", "https://a.com"])
    }

    @Test func collectsDestinations() {
        let plain = PlainText(markdown: "[a](<um dois.md>) ![b](Attachments/x%20y.png) [c]() [d](https://e.com/(f) \"t\")")
        #expect(plain.links == ["um dois.md", "Attachments/x%20y.png", "https://e.com/(f)"])
    }

    @Test func buildsQuotedPatterns() {
        #expect(SearchQuery("foo bar").pattern == #""foo"* "bar"*"#)
        #expect(SearchQuery(#"a"b"#).pattern == #""a""b"*"#)
        #expect(SearchQuery("- !").isEmpty)
        #expect(SearchQuery("a - => 🚀 -", findsPunctuation: true).symbols == ["-", "=>", "🚀"])
        #expect(SearchQuery("🚀 🚀 ❤️").symbols == ["🚀", "❤"])
        #expect(SearchQuery(String(repeating: "x ", count: 1_000)).pattern?.count == 32 * 5 - 1)
    }

    @Test(arguments: [
        ("# Reunião 10/12: decisões", "Reunião 10-12- decisões"),
        ("**Plano** *B*", "Plano B"),
        ("  .oculto.  ", "oculto"),
        ("a?b*c\"d<e>f|g#h^i[j]", "abcdefghij"),
        ("tab\taqui   e   ali", "tab aqui e ali"),
        ("../../etc/passwd", "-..-etc-passwd"),
        ("🚀 Lançar", "🚀 Lançar"),
    ])
    func fileNames(body: String, name: String) {
        #expect(MirrorFileName.base(for: body) == name)
    }

    @Test func fileNamesHaveALimitAndAFallback() {
        let long = MirrorFileName.base(for: String(repeating: "ã", count: 500))
        #expect(long.utf8.count == 200)
        #expect(["Nota sem título", "Untitled note"].contains(MirrorFileName.base(for: "")))
        #expect(["Nota sem título", "Untitled note"].contains(MirrorFileName.base(for: "???")))
        #expect(MirrorFileName.isDerived("Plano 12", from: "Plano"))
        #expect(!MirrorFileName.isDerived("Plano novo", from: "Plano"))
    }
}
