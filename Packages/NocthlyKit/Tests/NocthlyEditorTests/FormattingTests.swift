import Foundation
import Testing
@testable import NocthlyEditor

private func toggle(_ format: InlineFormat, _ text: String) -> String? {
    edited(text) { InlineFormatting.toggle(format, in: $0, selection: $1) }
}

struct InlineFormattingTests {
    @Test func aSelectionGoesInAndOut() {
        #expect(toggle(.bold, "um ‹dois› três") == "um **‹dois›** três")
        #expect(toggle(.bold, "um **‹dois›** três") == "um ‹dois› três")
        #expect(toggle(.bold, "um ‹**dois**› três") == "um ‹dois› três")
        #expect(toggle(.italic, "‹a›") == "*‹a›*")
        #expect(toggle(.strikethrough, "~~‹a›~~") == "‹a›")
        #expect(toggle(.code, "‹a›") == "`‹a›`")
    }

    @Test func spacesStayOutside() {
        #expect(toggle(.bold, "a‹ b ›c") == "a **‹b›** c")
    }

    @Test func partOfAFormattedText() {
        #expect(toggle(.bold, "**um ‹dois› três**") == "**um** ‹dois› **três**")
        #expect(toggle(.bold, "**‹um› dois**") == "‹um› **dois**")
    }

    @Test func aWiderSelectionAbsorbsWhatItCovers() {
        #expect(toggle(.bold, "‹um **dois** três›") == "**‹um dois três›**")
        #expect(toggle(.bold, "‹um **do›is** três") == "**‹um do›is** três")
        #expect(toggle(.italic, "‹um **dois**›") == "*‹um **dois**›*")
    }

    @Test func otherFormatsAreNeverCutInTwo() {
        #expect(toggle(.italic, "‹um **do›is** três") == "*‹um **do›is*** três")
        #expect(toggle(.bold, "`a ‹b›` c") == "**`a ‹b›`** c")
        #expect(toggle(.italic, "***‹a› c***") == "**‹a› c**")
        #expect(toggle(.bold, "**um `‹dois›` três**") == "**um** `‹dois›` **três**")
        #expect(toggle(.italic, "***a** ‹b›*") == "***a*** ‹b›")
    }

    @Test func formatsNest() {
        #expect(toggle(.italic, "**‹a›**") == "***‹a›***")
        #expect(toggle(.bold, "***‹a›***") == "*‹a›*")
        #expect(toggle(.italic, "***‹a›***") == "**‹a›**")
    }

    @Test func eachLineIsFormattedOnItsOwn() {
        #expect(toggle(.bold, "- ‹um\n\n- [ ] dois\n# três›") == "- **‹um**\n\n- [ ] **dois**\n# **três›**")
        #expect(toggle(.bold, "‹**um**\n- **dois**›") == "‹um\n- dois›")
        #expect(toggle(.bold, "‹**um**\n- dois›") == "‹**um**\n- **dois›**")
        #expect(toggle(.bold, "| ‹a | b› |\n|-|-|") == "| **‹a** | **b›** |\n|-|-|")
        #expect(toggle(.bold, "```\n‹a›\n```") == nil)
    }

    @Test func atTheCaret() {
        #expect(toggle(.bold, "um ^") == "um **^**")
        #expect(toggle(.bold, "um **^**") == "um ^")
        #expect(toggle(.italic, "**^**") == "***^***")
        #expect(toggle(.italic, "***^***") == "**^**")
        #expect(toggle(.bold, "pala^vra") == "**pala^vra**")
        #expect(toggle(.bold, "**pala^vra**") == "pala^vra")
        #expect(toggle(.bold, "um **dois^**") == "um **dois**^")
        #expect(toggle(.code, "`a^`") == "`a`^")
    }

    @Test func emojiAndAccentsAreNotCut() {
        #expect(toggle(.bold, "a‹👩‍👩‍👧›b") == "a**‹👩‍👩‍👧›**b")
        #expect(toggle(.bold, "cafe\u{301}^s") == "**cafe\u{301}^s**")
    }

    @Test func backticksInsideCode() {
        #expect(toggle(.code, "‹a`b›") == "`` ‹a`b› ``")
    }

    @Test(arguments: 0..<30)
    func togglingTwiceGivesTheTextBack(seed: Int) {
        var generator = SeededGenerator(seed: UInt64(seed + 7))
        let words = ["um", "dois ", "três", " ", "👩‍👩‍👧", "é", "\n", "- ", "ok,", "(a)", "# "]
        for _ in 0..<40 {
            let document = MarkdownDocument((0..<12).map { _ in words.randomElement(using: &generator) ?? "" }.joined())
            let lower = Int.random(in: 0..<document.count, using: &generator)
            let selection = lower..<Int.random(in: lower + 1...document.count, using: &generator)
            for format in InlineFormat.allCases {
                guard let on = InlineFormatting.toggle(format, in: document, selection: selection) else { continue }
                let active = Marked(document: document, selection: selection).applying(on)
                // Next to a letter, punctuation can keep the markers from meaning anything. Then there is nothing to undo.
                guard InlineFormatting.isActive(format, in: active.document, selection: active.selection),
                      let off = InlineFormatting.toggle(format, in: active.document, selection: active.selection) else { continue }
                #expect(active.applying(off).document.text == document.text)
            }
        }
    }
}

struct BlockFormattingTests {
    private func heading(_ level: Int, _ text: String) -> String? {
        edited(text) { BlockFormatting.setHeading(level, in: $0, selection: $1) }
    }

    private func list(_ kind: BlockFormatting.ListKind, _ text: String) -> String? {
        edited(text) { BlockFormatting.toggleList(kind, in: $0, selection: $1) }
    }

    @Test func headings() {
        #expect(heading(1, "um^") == "# um^")
        #expect(heading(1, "# um^") == "um^")
        #expect(heading(3, "# um^") == "### um^")
        #expect(heading(2, "  - [ ] um^") == "## um^")
        #expect(heading(2, "‹a\n\nb›") == "## ‹a\n\n## b›")
        #expect(heading(0, "> - um^") == "um^")
        #expect(heading(1, "^") == "# ^")
        #expect(heading(1, "```\na^") == nil)
    }

    @Test func listsConvertIntoEachOther() {
        #expect(list(.bullet, "um^") == "- um^")
        #expect(list(.bullet, "- um^") == "um^")
        #expect(list(.numbered, "‹a\nb\nc›") == "1. ‹a\n2. b\n3. c›")
        #expect(list(.task, "‹1. a\n2. b›") == "‹- [ ] a\n- [ ] b›")
        #expect(list(.task, "# um^") == "- [ ] um^")
        #expect(list(.bullet, "‹- a\nb›") == "‹- a\n- b›")
        #expect(list(.task, "^") == "- [ ] ^")
        #expect(list(.task, "> um^") == "> - [ ] um^")
    }

    @Test func childrenFollowTheWidthOfTheirParent() {
        #expect(list(.numbered, "- a^\n  - b") == "1. a^\n   - b")
        #expect(list(.bullet, "1. a^\n   - b") == "- a^\n  - b")
        #expect(list(.task, "- a^\n  - b") == "- [ ] a^\n  - b")
    }

    @Test func quotes() {
        let quote = { edited($0, BlockFormatting.toggleQuote) }
        #expect(quote("‹a\n\nb›") == "> ‹a\n> \n> b›")
        #expect(quote("‹> a\n> \n> b›") == "‹a\n\nb›")
        #expect(quote("> > a^") == "> a^")
        #expect(quote("^") == "> ^")
    }

    @Test func codeBlocks() {
        let code = { edited($0, BlockFormatting.toggleCodeBlock) }
        #expect(code("^") == "```\n^\n```")
        #expect(code("a\nb^\nc") == "a\n```\nb^\n```\nc")
        #expect(code("‹a\nb›") == "```\n‹a\nb›\n```")
        #expect(code("x\n```swift\na^\n```\ny") == "x\na^\ny")
        #expect(code("```\na^\n```") == "a^")
        #expect(code("```^") == "^")
    }

    @Test func blocksGetLinesOfTheirOwn() {
        let divider = { edited($0, BlockFormatting.insertDivider) }
        #expect(divider("^") == "---\n^")
        #expect(divider("texto^") == "texto\n\n---\n^")
        #expect(divider("texto\n^\nfim") == "texto\n\n---\n^fim")
        #expect(divider("te^xto\nfim") == "texto\n\n---\n^fim")
        let table = { edited($0) { BlockFormatting.insertTable(columns: ["A", "B"], in: $0, selection: $1) } }
        #expect(table("^") == "| ‹A› | B |\n| --- | --- |\n|  |  |")
        #expect(table("x^") == "x\n\n| ‹A› | B |\n| --- | --- |\n|  |  |")
    }

    @Test func links() {
        let link = { edited($0, BlockFormatting.link) }
        #expect(link("um ‹dois›") == "um [dois](^)")
        #expect(link("um ^") == "um [^]()")
        #expect(link("‹https://a.b›") == "[^](https://a.b)")
        #expect(link("[do^is](https://a.b)") == "[dois](‹https://a.b›)")
    }

    @Test func imagesGoOnTheirOwnLine() {
        let image = { edited($0) { BlockFormatting.insertImage(path: "a.png", in: $0, selection: $1) } }
        #expect(image("^") == "![](a.png)\n^")
        #expect(image("um^ dois") == "um\n![](a.png)\n^ dois")
        #expect(image("- ^") == "- ![](a.png)\n^")
        #expect(image("^\nfim") == "![](a.png)\n^fim")
        #expect(edited("^") { BlockFormatting.insertImage(path: "a b.png", in: $0, selection: $1) } == "![](<a b.png>)\n^")
    }
}

struct FormatReaderTests {
    private func formats(_ text: String) -> EditorFormats {
        let marked = Marked(text)
        return EditorFormats(marked.document, selection: marked.selection)
    }

    @Test func whatTheToolbarShows() {
        #expect(formats("## a ***b^***").heading == 2)
        #expect(formats("## a ***b^***").isBold && formats("## a ***b^***").isItalic)
        #expect(!formats("## a^ ***b***").isBold)
        #expect(formats("**^**").isBold && !formats("**^**").isItalic)
        #expect(formats("> - [x] `a^`").isTaskList && formats("> - [x] `a^`").isQuote && formats("> - [x] `a^`").isCode)
        #expect(!formats("- [ ] a^").isBulletList)
        #expect(formats("```\n**a^**").isCodeBlock && !formats("```\n**a^**").isBold)
        #expect(formats("‹**a** **b**›") == EditorFormats())
    }
}
