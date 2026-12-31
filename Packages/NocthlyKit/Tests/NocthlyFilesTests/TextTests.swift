import Foundation
import NocthlyCore
import Testing
@testable import NocthlyFiles

struct TextTests {
    @Test func readsTextsHoweverTheyWereWritten() throws {
        let text = "Ação, coração e €"
        #expect(TextDecoding.text(Data(text.utf8)) == text)
        #expect(TextDecoding.text(Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)) == text)
        #expect(TextDecoding.text(Data([0xFF, 0xFE]) + (try #require(text.data(using: .utf16LittleEndian)))) == text)
        #expect(TextDecoding.text(Data([0xFE, 0xFF]) + (try #require(text.data(using: .utf16BigEndian)))) == text)
        #expect(TextDecoding.text(Data([0x41, 0xE7, 0xE3, 0x6F, 0x20, 0x80])) == "Ação €")
        // Cut in the middle of the last letter.
        #expect(TextDecoding.text(Data(text.utf8).dropLast()) == "Ação, coração e ")
        #expect(!TextDecoding.isText(Data([0x41, 0x00, 0x42])))
    }

    @Test func webPagesKeepOnlyWhatIsRead() throws {
        let page = """
            <!DOCTYPE html><html><head><title>Pre&ccedil;os &amp; prazos</title><style>p { color: red }</style><script>if (a < b) alert("x")</script></head>
            <body onload="steal()"><!-- hidden --><nav><ul><li><a href="https://example.com">In&iacute;cio</a></li><li>Two</li></ul></nav>
            <h2>Plans</h2><p>One   line
            <b>bold</b>.<br>Next</p><SCRIPT src="https://example.com/x.js"></SCRIPT><img src="https://example.com/i.png" alt="A chart">
            <table><tr><th>Name</th><th>Price</th></tr><tr><td>Basic</td><td>R$ 10</td></tr></table>
            <pre>a  b
              c</pre><ol><li>x</li><li>y</li></ol>5 &lt; 6 &#8212; &unknown;</body></html>
            """
        #expect(try WebPage.text(page) == """
            # Preços & prazos

            - Início
            - Two

            ## Plans

            One line bold.
            Next

            [image: A chart]

            | Name | Price |
            | --- | --- |
            | Basic | R$ 10 |

            a  b
              c

            1. x
            2. y

            5 < 6 — &unknown;
            """)
    }

    @Test func brokenPagesStillEnd() throws {
        #expect(try WebPage.text("a < b and <b>c") == "a < b and c")
        #expect(try WebPage.text("<p>x<script>never closed") == "x")
        #expect(try WebPage.text("<p>x<a href=\"never closed") == "x")
        #expect(try WebPage.text(String(repeating: "<table><tr><td>", count: 3000) + "deep").contains("deep"))
        #expect(try WebPage.text("") == "")
        // The text of the ones that are too deep goes to the cell around them, and what comes after them is still in its place.
        let deep = String(repeating: "<table><tr><td>", count: 20) + "deep" + String(repeating: "</td></tr></table>", count: 20)
        #expect(try WebPage.text(deep + "<p>after</p>") == "deep\n\nafter")
        // Also inside the cell that held the last one.
        for depth in [7, 8, 9, 12] {
            let page = String(repeating: "<table><tr><td>", count: depth) + "<table><tr><td>inner</td></tr></table><p>Regards, Ana</p>"
                + String(repeating: "</td></tr></table>", count: depth)
            #expect(try WebPage.text(page) == "inner\nRegards, Ana", "\(depth)")
        }
    }

    @Test func safariArchivesAreOpened() throws {
        let archive: [String: Any] = ["WebMainResource": ["WebResourceData": Data("<h1>Saved</h1>".utf8), "WebResourceURL": "https://example.com"]]
        let data = try PropertyListSerialization.data(fromPropertyList: archive, format: .binary, options: 0)
        #expect(WebArchive.html(in: data) == "<h1>Saved</h1>")
        #expect(WebArchive.html(in: Data("bplist00".utf8)) == nil)
    }
}
