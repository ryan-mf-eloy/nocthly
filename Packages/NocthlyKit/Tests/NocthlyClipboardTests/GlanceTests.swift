import Foundation
import Testing
@testable import NocthlyClipboard

struct HTMLGlanceTests {
    @Test(arguments: [
        "<meta charset='utf-8'>Olá",
        "<meta charset='utf-8'><span style=\"color: rgb(32, 33, 36); font-family: arial; font-size: 14px; font-style: normal; font-weight: 400; background-color: rgb(255, 255, 255); text-decoration-thickness: initial; display: inline !important;\">Olá</span>",
        "<html><head><title>Página</title><style>b { color: red }</style></head><body><p class=\"p1\">Olá</p></body></html>",
        "<b style=\"font-weight:normal;\" id=\"docs-internal-guid-1\"><span style=\"font-size:11pt;font-weight:400\">Olá</span></b>",
        "<div>Olá<br></div><!--EndFragment-->", "<table><tr><td>Olá</td></tr></table>", "<span title=\"a > b\">Olá</span>",
    ]) func saysNothingMore(html: String) {
        let glance = HTMLGlance(html)
        #expect(!glance.isFormatted)
        #expect(glance.text.trimmingCharacters(in: .whitespacesAndNewlines) == "Olá")
    }

    @Test(arguments: [
        "<strong>Olá</strong>", "<span style='font-weight:700'>Olá</span>", "<i>Olá</i>", "<span style=\"font-style: italic\">Olá</span>",
        "<span style=\"text-decoration: underline\">Olá</span>", "<a href=\"https://example.com\">Olá</a>", "<h2>Olá</h2>", "<ul><li>Olá</li></ul>",
        "<table><tr><td>O</td><td>lá</td></tr></table>", "<pre>Olá</pre>", "Olá <img src=\"a.png\">",
        "<div style=\"color:#ccc\"><span style=\"color:#569cd6\">let</span> a</div>", "<p style=\"font-size:18px\">Olá</p><p style=\"font-size:12px\">mundo</p>",
    ]) func saysMore(html: String) { #expect(HTMLGlance(html).isFormatted) }

    @Test func readsWhatAPersonSees() {
        let html = "<h1>T&iacute;tulo &nada;</h1>\n<p>Um &lt;dois&gt;\n  &#233; &#x1F382; &amp;c</p><ul><li>a</li><li>b</li></ul><script>if (a < b) {}</script>fim & \"nada\""
        let lines = HTMLGlance(html).text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // A name nobody uses stays as it came.
        #expect(lines == ["Título &nada;", "Um <dois>   é 🎂 &c", "a", "b", "fim & \"nada\""])
    }

    @Test func aLinkIsNamedOnlyWhenThereIsNothingElse() {
        #expect(HTMLGlance("<meta charset='utf-8'><a href='https://a.com'><b>Plano</b></a>").linkText == "Plano")
        #expect(HTMLGlance("Veja <a href='https://a.com'>o plano</a>").linkText == nil)
        #expect(HTMLGlance("<a href='https://a.com'>um</a> <a href='https://b.com'>dois</a>").linkText == nil)
        #expect(HTMLGlance("sem link").linkText == nil)
    }

    @Test(arguments: ["<", "<a", "<a href=\"", "<!-- sem fim", "&", "&#x110000;", "<style>", "</", "<>", "a<b"]) func brokenHTMLIsNoProblem(html: String) {
        _ = HTMLGlance(html).text
    }
}

struct RTFGlanceTests {
    private static let start = "{\\rtf1\\ansi\\ansicpg1252\\cocoartf2822{\\fonttbl\\f0\\fswiss\\fcharset0 Helvetica;\\f1\\fnil Menlo;}\n{\\colortbl;\\red255\\green255\\blue255;\\red9\\green9\\blue9;}\n{\\*\\expandedcolortbl;;\\cssrgb\\c0;}\n\\pard\\tx720\\pardirnatural\\partightenfactor0\n"

    private func glance(_ body: String) -> RTFGlance { RTFGlance(Data((Self.start + body + "}").utf8)) }

    @Test func oneFontInOneColourSaysNothing() {
        let glance = glance("\\f0\\fs24 \\cf2 Ol\\'e1, \\uc0\\u55356 \\u57218 \\\nmundo \\{1\\}")
        #expect(glance.text == "Olá, 🎂\nmundo {1}")
        #expect(!glance.isFormatted)
    }

    @Test(arguments: [
        "\\f0\\fs24 Oi \\b mundo", "\\f0\\fs24 \\i Oi", "\\f0 \\ul Oi\\ulnone", "\\f0 Oi \\f1 mundo", "\\fs24 Oi \\fs36 mundo", "\\cf0 let \\cf2 a",
        "{\\field{\\*\\fldinst{HYPERLINK \"https://a.com\"}}{\\fldrslt Oi}}", "\\trowd\\cellx1 Oi\\cell\\row", "{\\pict\\pngblip 8950}Oi",
    ]) func whatChangesSaysMore(body: String) { #expect(glance(body).isFormatted) }

    @Test func theAddressOfALinkIsNotText() {
        #expect(glance("\\f0 Veja {\\field{\\*\\fldinst{HYPERLINK \"https://a.com\"}}{\\fldrslt o plano}}.").text == "Veja o plano.")
    }

    @Test func oldReadersGetAReplacementAndWeDoNot() { #expect(glance("\\f0 caf\\u233?s \\u8212 -").text == "cafés \u{2014}") }

    @Test(arguments: ["", "{", "}", "\\", "\\'", "\\'9", "\\u", "\\b", "}}}}Oi"]) func brokenRTFIsNoProblem(text: String) { _ = RTFGlance(Data(text.utf8)) }
}

struct ImageHeaderTests {
    private typealias Size = ImageHeader.Size

    @Test func readsThePNG() { #expect(ImageHeader.size(of: samplePNG) == Size(width: 1_200, height: 800)) }

    @Test func readsTheGIF() { #expect(ImageHeader.size(of: Data("GIF89a".utf8) + Data([0x40, 0x01, 0xC8, 0x00, 0])) == Size(width: 320, height: 200)) }

    /// A directory with a short, a long and an orientation.
    private func tiff(isLittle: Bool, orientation: UInt8 = 1) -> Data {
        func number(_ value: Int, _ length: Int) -> [UInt8] {
            let bytes = (0..<length).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
            return isLittle ? bytes : bytes.reversed()
        }
        func entry(_ tag: Int, _ kind: Int, _ value: Int) -> [UInt8] {
            number(tag, 2) + number(kind, 2) + number(1, 4) + (kind == 3 ? number(value, 2) + [0, 0] : number(value, 4))
        }
        let start: [UInt8] = isLittle ? [0x49, 0x49] : [0x4D, 0x4D]
        let entries = entry(0x100, 3, 640) + entry(0x101, 4, 480) + entry(0x112, 3, Int(orientation))
        return Data(start + number(42, 2) + number(8, 4) + number(3, 2) + entries)
    }

    @Test(arguments: [true, false]) func readsTheTIFF(isLittle: Bool) {
        #expect(ImageHeader.size(of: tiff(isLittle: isLittle)) == Size(width: 640, height: 480))
        #expect(ImageHeader.size(of: tiff(isLittle: isLittle, orientation: 6)) == Size(width: 480, height: 640))
    }

    private func jpeg(orientation: UInt8?) -> Data {
        var data = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 4, 1, 1])
        if let orientation {
            let exif = Data("Exif\0\0".utf8) + tiff(isLittle: false, orientation: orientation)
            data += Data([0xFF, 0xE1, UInt8((exif.count + 2) >> 8), UInt8(truncatingIfNeeded: exif.count + 2)]) + exif
        }
        return data + Data([0xFF, 0xC4, 0, 3, 0, 0xFF, 0xFF, 0xC2, 0, 11, 8, 0x0B, 0xD0, 0x0F, 0xC0, 3])
    }

    @Test func readsTheJPEGAndHowItWasHeld() {
        #expect(ImageHeader.size(of: jpeg(orientation: nil)) == Size(width: 4_032, height: 3_024))
        #expect(ImageHeader.size(of: jpeg(orientation: 1)) == Size(width: 4_032, height: 3_024))
        #expect(ImageHeader.size(of: jpeg(orientation: 6)) == Size(width: 3_024, height: 4_032))
    }

    @Test func aBrokenImageHasNoSize() {
        for image in [samplePNG, tiff(isLittle: true), jpeg(orientation: 6)] {
            for length in 0..<min(image.count, 22) { #expect(ImageHeader.size(of: image.prefix(length)) == nil) }
        }
        #expect(ImageHeader.size(of: Data("nada disso".utf8)) == nil)
    }

    /// A slice does not start at zero.
    @Test func readsAPieceOfSomethingBigger() {
        #expect(ImageHeader.size(of: (Data(repeating: 0, count: 9) + samplePNG).dropFirst(9)) == Size(width: 1_200, height: 800))
    }
}
