import Foundation
import NocthlyCore
import Testing
@testable import NocthlyEditor

private func paste(_ text: String, html: String? = nil, into marked: String) -> String? {
    edited(marked) { PasteRules.edit(pasting: text, html: html, in: $0, selection: $1) }
}

struct PasteTests {
    @Test func anAddressOverWordsMakesALink() {
        #expect(paste("https://a.b/c?d=1", into: "veja ‹isto› já") == "veja [isto](https://a.b/c?d=1)^ já")
        #expect(paste(" https://a.b\n", into: "‹isto›") == "[isto](https://a.b)^")
        #expect(paste("https://a.b", into: "^") == "https://a.b^")
        #expect(paste("https://a.b", into: "‹https://c.d›") == "https://a.b^")
        #expect(paste("https://a.b", into: "[x](‹https://c.d›)") == "[x](https://a.b^)")
        #expect(paste("https://a.b e mais", into: "‹isto›") == "https://a.b e mais^")
        #expect(paste("javascript:alert(1)", into: "‹isto›") == "javascript:alert(1)^")
        #expect(paste("https://a.b", into: "```\n‹isto›\n```") == "```\nhttps://a.b^\n```")
    }

    @Test func lineBreaksFollowTheDocument() {
        #expect(paste("a\r\nb\rc", into: "^") == "a\nb\nc^")
        #expect(paste("a\nb", into: "x\r\n^") == "x\r\na\r\nb^")
        #expect(paste("a\nb", into: "> ^") == "> a\n> b^")
    }

    @Test func richTextOnlyWhereItHelps() {
        #expect(paste("a b", html: "<p>a <b>b</b></p>", into: "^") == "a **b**^")
        #expect(paste("a b", html: "<p><span style='color:red'>a b</span></p>", into: "^") == "a b^")
        #expect(paste("a b", html: "<p>a <b>b</b></p>", into: "```\n^\n```") == "```\na b^\n```")
        #expect(paste("a\tb\n1\t2", into: "^") == "| a | b |\n| --- | --- |\n| 1 | 2 |^")
    }

    @Test func aPictureWinsOverItsOwnAddress() {
        #expect(PasteRules.isPictureFirst(text: "https://a.b/foto.jpg", hasStyledText: false))
        #expect(PasteRules.isPictureFirst(text: "", hasStyledText: true))
        // The drawing of a cell or of a paragraph that came along with its text.
        #expect(!PasteRules.isPictureFirst(text: "https://a.b", hasStyledText: true))
        #expect(!PasteRules.isPictureFirst(text: "Total: 12", hasStyledText: false))
    }
}

struct HTMLConverterTests {
    @Test func pageContent() {
        let html = """
        <html><head><style>p { color: red }</style></head><body><!--StartFragment--><h2>Título &amp; mais</h2>
        <p>Um <strong>forte </strong>e <em>leve</em>,<br>com <a href="https://a.b/c">link</a> e <code>code</code>.</p>
        <ul><li>um</li><li>dois<ol><li>a</li><li>b</li></ol></li></ul>
        <blockquote><p>dito</p></blockquote><hr>
        <pre><code class="language-swift">let a = 1 &lt; 2
        </code></pre><!--EndFragment--></body></html>
        """
        #expect(HTMLConverter.markdown(from: html) == """
        ## Título & mais

        Um **forte** e *leve*,
        com [link](https://a.b/c) e `code`.

        - um
        - dois
          1. a
          2. b

        > dito

        ---

        ```swift
        let a = 1 < 2
        ```
        """)
    }

    @Test func googleDocsWrapsEverythingInBold() {
        let html = "<b style=\"font-weight:normal;\" id=\"docs\"><p><span style=\"font-weight:400\">um </span><span style=\"font-weight:700\">dois</span></p></b>"
        #expect(HTMLConverter.markdown(from: html) == "um **dois**")
    }

    @Test func tables() {
        let html = "<table><thead><tr><th>A</th><th>B</th></tr></thead><tbody><tr><td><p>1</p></td><td>x|y<br>z</td></tr></tbody></table>"
        #expect(HTMLConverter.markdown(from: html) == "| A | B |\n| --- | --- |\n| 1 | x\\|y z |")
    }

    @Test func checklists() {
        let html = "<ul><li><input type=\"checkbox\" checked> feito</li><li><input type=\"checkbox\"> fazer</li></ul>"
        #expect(HTMLConverter.markdown(from: html) == "- [x] feito\n- [ ] fazer")
    }

    @Test func plainTextIsBetterThanEmptyFormatting() {
        #expect(HTMLConverter.markdown(from: "<meta charset='utf-8'><p>só texto</p><p>e mais</p>") == nil)
        let code = "<div style=\"font-family: Menlo, monospace; white-space: pre;\"><div><b>let</b> a</div></div>"
        #expect(HTMLConverter.markdown(from: code) == nil)
        #expect(HTMLConverter.markdown(from: "") == nil)
    }

    @Test func linksThatAreNotWebAddressesAreDropped() {
        #expect(HTMLConverter.markdown(from: "<b>x</b> <a href='javascript:alert(1)'>a</a> <a href=\"file:///etc\">b</a>") == "**x** a b")
        #expect(HTMLConverter.markdown(from: "<a href='https://a.b'>https://a.b</a>") == "https://a.b")
    }

    @Test(arguments: ["<", "<b", "<b>", "</b></ul></li>", "<li>x", "<a href=", "&#x110000;<b>&bogus; &</b>", "<td><b>x</b></td></table>", "<pre>", "<ul></ul><b>é</b>", "<!-- <b>x</b>"])
    func brokenHTMLIsHarmless(_ html: String) {
        _ = HTMLConverter.markdown(from: html)
    }
}

struct SlashMenuTests {
    @Test func filtersByEitherLanguage() {
        #expect(SlashEntry.filter("", actions: []).count == SlashEntry.builtIn.count)
        #expect(SlashEntry.filter("h2", actions: []) == [.command(.heading(2))])
        #expect(SlashEntry.filter("Título 1", actions: []) == [.command(.heading(1))])
        #expect(SlashEntry.filter("citação", actions: []) == [.command(.quote)])
        #expect(SlashEntry.filter("checklist", actions: []) == [.command(.taskList)])
        #expect(SlashEntry.filter("numerada", actions: []) == [.command(.numberedList)])
        #expect(SlashEntry.filter("xyz", actions: []).isEmpty)
    }

    @Test func leavesOutWhatTheScreenCannotDo() {
        #expect(SlashEntry.filter("", actions: [], without: [.image, .noteLink]).count == SlashEntry.builtIn.count - 2)
        #expect(SlashEntry.filter("imagem", actions: [], without: [.image]).isEmpty)
    }

    @Test func actionsComeLast() {
        let action = EditorSlashAction(id: "resumir", title: "Resumir", symbol: "sparkles")
        #expect(SlashEntry.filter("", actions: [action]).last == .action(action))
        #expect(SlashEntry.filter("resu", actions: [action]) == [.action(action)])
    }

    @Test func everyEntryHasWordsAndAnIcon() {
        for entry in SlashEntry.builtIn { #expect(!entry.title.isEmpty && !entry.symbol.isEmpty) }
        #expect(Set(SlashEntry.builtIn.map(\.id)).count == SlashEntry.builtIn.count)
    }

    @Test func datesFollowTheLanguage() throws {
        let zone = try #require(TimeZone(identifier: "UTC"))
        let date = Date(timeIntervalSince1970: 1_798_632_000)
        #expect(SlashEntry.dateText(date, in: .portuguese, timeZone: zone) == "30 de dezembro de 2026")
        #expect(SlashEntry.dateText(date, in: .english, timeZone: zone) == "December 30, 2026")
    }
}
