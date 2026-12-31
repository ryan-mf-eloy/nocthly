import CoreGraphics
import Foundation
import NocthlyCore
import NocthlyDesign
import Testing
@testable import ClipboardFeature

struct ClipFaceTests {
    @Test func aFewWordsAreLargeAndMoreAreNot() {
        #expect(ClipFace(clip("482 913")).look == .text("482 913", isLarge: true))
        let long = "A sentence that somebody wrote to somebody else about the plan for the week."
        #expect(ClipFace(clip(long)).look == .text(long, isLarge: false))
        #expect(ClipFace(clip(long)).width > ClipFace(clip("482 913")).width)
    }

    @Test func aPictureKeepsItsShapeWithinReason() {
        func width(_ pixels: (Int, Int)) -> CGFloat { ClipFace(Clip(kind: .image, pixelWidth: pixels.0, pixelHeight: pixels.1)).width }
        #expect(width((1_600, 900)) > width((900, 900)))
        #expect(width((9_000, 100)) == width((4_000, 100)))
        #expect(width((100, 9_000)) >= 100)
    }

    @Test func aColorIsAColorAndAnythingElseIsText() {
        #expect(ClipFace(clip("#8B7CFF", .color)).look == .color(NColorValue(hex: "#8B7CFF") ?? NColorValue(white: 0)))
        #expect(ClipFace(clip("teal", .color)).look == .text("teal", isLarge: true))
    }

    @Test func aLinkWithoutATitleSaysWhereItGoes() {
        guard case .link(let link, let title) = ClipFace(clip("https://www.example.com/a%20b", .link)).look else { return #expect(Bool(false)) }
        #expect(link.host == "example.com")
        #expect(title == "a b")
    }

    @Test func onlyTheBeginningOfALongTextIsRead() {
        let sample = ClipFace.sample(of: "\n\n  " + String(repeating: "x", count: 100_000), isCode: false)
        #expect(sample.text.count == ClipFace.sampleLength)
        #expect(sample.isCut)
        #expect(ClipFace(clip(String(repeating: "word ", count: 10_000))).isCut)
    }

    @Test func codeLosesTheIndentationItAllShares() {
        #expect(ClipFace.sample(of: "\n        if a {\n            b()\n        }\n", isCode: true).text == "if a {\n    b()\n}")
        #expect(ClipFace.sample(of: "  one\n\n\n  two  ", isCode: false).text == "one\ntwo")
    }

    @Test func buttonsFitWhateverItIs() {
        for kind in Clip.Kind.allCases {
            #expect(ClipFace(clip("a", kind)).minimum >= 84)
            #expect(ClipFace(clip("a", kind, isFormatted: true)).minimum >= 112)
        }
        // What does not fit has one more, to see it larger, beside the others and never over the text.
        let long = String(repeating: "word ", count: 100)
        for (isFormatted, count) in [(false, 4), (true, 5)] {
            let clip = clip(long, isFormatted: isFormatted), face = ClipFace(clip)
            #expect(face.buttons(of: clip) == count)
            #expect(face.minimum >= CGFloat(count) * 28)
        }
        let picture = Clip(kind: .image, pixelWidth: 1_600, pixelHeight: 900)
        #expect(ClipFace(picture).buttons(of: picture) == 3, "on a picture it has a corner of its own")
    }

    @Test func aPictureTakesTheHeightItHasAtThatWidth() {
        func height(_ width: Int?, _ height: Int?) -> CGFloat { ClipLargeView.height(ofPicture: Clip(kind: .image, pixelWidth: width, pixelHeight: height)) }
        #expect(height(64, 64) == 72, "a small one is not blown up")
        #expect(height(1_264, 400) == 208)
        #expect(height(nil, nil) == .infinity)
    }
}

struct CodeGuessTests {
    @Test(arguments: [
        ("let panel = NotchPanel(frame: frame, hidden: true)", "swift"), ("{\"a\": 1, \"b\": [2]}", "json"), ("<div class=\"a\">b</div>", "html"),
        ("SELECT id FROM clip WHERE kind = 'text'", "sql"), ("git push origin main", "sh"), ("cd ./Packages", "sh"),
        ("const total = items.map(item => item.price);", "ts"), ("def total(items):\n    return sum(items)", "python"), ("func main() {\n    x := 1\n}", "go"),
    ])
    func code(_ text: String, _ language: String) { #expect(CodeGuess(text, from: nil)?.language == language) }

    @Test(arguments: [
        "Oi, Marina! O vídeo fica pronto hoje à tarde (se tudo der certo).", "Let me know when you are back.", "import taxes went up again this year",
        "make sure that everybody is there", "Rua das Laranjeiras, 210, sala 4", "482 913", "select the best photo from the trip", "open the door",
        "For the meeting:\n- slides\n- demo\n- questions", "a@b.com", "Total: R$ 1.200,00 (pago)",
    ])
    func prose(_ text: String) { #expect(CodeGuess(text, from: nil) == nil) }

    @Test func anEditorTipsTheScales() {
        let text = "row.tiles.first"
        #expect(CodeGuess("return tiles.first", from: nil) == nil)
        #expect(CodeGuess("total(of: rows)\nprint", from: "com.apple.dt.Xcode") != nil)
        #expect(CodeGuess(text, from: "com.apple.mail") == nil)
    }
}

struct ClipLinkTests {
    @Test(arguments: [
        ("https://github.com/a/b", "github"), ("https://acme.slack.com/archives/1", "slack"), ("https://docs.google.com/spreadsheets/d/1", "google-sheets"),
        ("https://acme.atlassian.net/wiki/x", "confluence"), ("https://acme.atlassian.net/browse/A-1", "jira"), ("https://developer.apple.com/design", "apple"),
    ])
    func services(_ address: String, _ service: String) { #expect(ClipLink(address).service == service) }

    /// A mark says who one is talking to, so an address that only mentions a name does not get it.
    @Test(arguments: ["https://notion.example.com", "https://github.com.example.org/a", "https://myslack.com", "https://example.com/figma.com", "https://acme.github.io"])
    func namesProveNothing(_ address: String) { #expect(ClipLink(address).service == nil) }

    @Test func theSiteIsWhatPeopleCallIt() {
        #expect(ClipLink("https://loja.exemplo.com.br/a").site == "exemplo")
        #expect(ClipLink("https://www.example.org").site == "example")
        #expect(ClipLink("https://www.example.org").path == "")
        #expect(ClipLink("http://192.168.0.1:8080/x").site == "192.168.0.1")
        #expect(ClipLink("http://localhost:3000").host == "localhost")
    }

    @Test func onlyPagesAreOpened() {
        #expect(ClipLink("https://example.com").isWeb)
        for address in ["mailto:a@example.com", "file:///etc/hosts", "javascript:alert(1)", "slack://open"] { #expect(!ClipLink(address).isWeb) }
        #expect(ClipLink("mailto:a@example.com").host == "mailto:")
    }
}

struct ColorNameTests {
    @Test func theSameColorInOtherWords() {
        #expect(NColorValue(hex: "#FF0000")?.names == ["rgb(255, 0, 0)", "hsl(0, 100%, 50%)"])
        #expect(NColorValue(hex: "#1E2148")?.names == ["rgb(30, 33, 72)", "hsl(236, 41%, 20%)"])
        #expect(NColorValue(hex: "#808080")?.names == ["rgb(128, 128, 128)", "hsl(0, 0%, 50%)"])
    }

    @Test func whatIsWrittenOnItCanBeRead() {
        #expect(NColorValue(hex: "#FFFFFF")?.ink == .black)
        #expect(NColorValue(hex: "#1E2148")?.ink == .white)
    }
}
