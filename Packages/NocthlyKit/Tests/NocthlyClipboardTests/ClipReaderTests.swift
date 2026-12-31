import Foundation
import NocthlyCore
import Testing
@testable import NocthlyClipboard

@MainActor
struct ClipReaderTests {
    private let board = FakePasteboard()
    private let date = Date(timeIntervalSinceReferenceDate: 5)

    private func data(_ text: String) -> Data { Data(text.utf8) }

    private func read(_ items: [[String: Data]], compress: @Sendable (Data) -> Data? = { _ in nil }) throws -> ClipReader.Outcome {
        board.copy(items)
        return ClipReader.clip(from: try #require(ClipReader.read(board)), source: .safari, at: date, compress: compress)
    }

    private func kept(
        _ items: [[String: Data]], compress: @Sendable (Data) -> Data? = { _ in nil }, _ location: SourceLocation = #_sourceLocation
    ) throws -> ClipReader.Result {
        guard case .kept(let result) = try read(items, compress: compress) else {
            throw Failure(location: location)
        }
        return result
    }

    private struct Failure: Error { var location: SourceLocation }

    private func types(_ result: ClipReader.Result) -> [[String]] { result.payload.items.map { $0.representations.map(\.type) } }

    // MARK: Text

    @Test func textKeepsWhatItSaysAndWhereItCameFrom() throws {
        let result = try kept([[PasteType.text: data("  Oi, Marina!\nTudo bem? ")]])
        #expect(result.clip.kind == .text)
        #expect(result.clip.text == "  Oi, Marina!\nTudo bem? ")
        #expect(result.clip.source == .safari)
        #expect(result.clip.copiedAt == date)
        #expect(!result.clip.hasFormatting)
        #expect(result.clip.byteCount == 24)
    }

    @Test func formattingComesFirstAndPrivateTypesAreLeftBehind() throws {
        let result = try kept([[
            PasteType.text: data("Olá"), PasteType.html: data("<b>Olá</b>"), PasteType.rtf: data("{\\rtf1 \\b Ol\\'e1}"),
            "com.example.private": data("1"), "com.apple.webarchive": data("2"), PasteType.source: data("a.b"),
        ]])
        #expect(types(result) == [[PasteType.rtf, PasteType.html, PasteType.text]])
        #expect(result.clip.hasFormatting)
        #expect(!board.reads.contains("com.example.private"))
        #expect(!board.reads.contains("com.apple.webarchive"))
    }

    @Test func formattingThatSaysNothingIsKeptButNotAnnounced() throws {
        let result = try kept([[
            PasteType.text: data("Olá, mundo"), PasteType.html: data("<meta charset='utf-8'><span style=\"color: rgb(1, 2, 3); font-weight: 400;\">Olá, mundo</span>"),
        ]])
        #expect(!result.clip.hasFormatting)
        #expect(types(result) == [[PasteType.html, PasteType.text]])
    }

    @Test func formattedTextWithoutPlainTextIsReadFromIt() throws {
        #expect(try kept([[PasteType.html: data("<p>Um</p><p>Dois &amp; três</p>")]]).clip.text == "Um\nDois & três")
        #expect(try kept([[PasteType.rtf: data("{\\rtf1\\ansi{\\fonttbl\\f0 Helvetica;}\\f0 Um\\par Dois}")]]).clip.text == "Um\nDois")
    }

    @Test func severalPiecesAreOneTextWithALineEach() throws {
        let result = try kept([[PasteType.text: data("um")], [PasteType.text: data("dois")]])
        #expect(result.clip.text == "um\ndois")
        #expect(result.payload.items.count == 2)
    }

    @Test func nothingToSeeIsNothing() throws {
        for items in [[[PasteType.text: data(" \n\t")]], [["com.example.private": data("1")]], [[PasteType.html: data("<meta charset='utf-8'>")]]] {
            guard case .nothing = try read(items) else { Issue.record("Kept \(items)"); continue }
        }
    }

    @Test func aHugeTextIsRefusedAndABigOneIsShortOnlyWhereItIsShown() throws {
        let big = String(repeating: "palavra ", count: ClipReader.Limit.shownCharacters / 4)
        let result = try kept([[PasteType.text: data(big)]])
        #expect(result.clip.text.count == ClipReader.Limit.shownCharacters)
        #expect(result.words == big)
        #expect(result.payload.byteCount == big.utf8.count)
        guard case .tooLarge = try read([[PasteType.text: Data(repeating: 0x61, count: ClipReader.Limit.text + 1)]]) else { Issue.record("Kept"); return }
    }

    @Test func tooMuchFormattingIsDroppedAndTheTextStays() throws {
        let html = data("<b>Oi</b>" + String(repeating: " ", count: ClipReader.Limit.formatting))
        let result = try kept([[PasteType.text: data("Oi"), PasteType.html: html]])
        #expect(types(result) == [[PasteType.text]])
        #expect(!result.clip.hasFormatting)
    }

    // MARK: Links

    @Test func aLinkIsOneAddressAndNothingElse() throws {
        let link = try kept([[PasteType.text: data(" https://example.com/a?b=c#d\n")]])
        #expect(link.clip.kind == .link)
        #expect(link.clip.text == "https://example.com/a?b=c#d")
        #expect(link.clip.title == nil)
        for text in ["veja https://example.com", "https://a.com https://b.com", "https://", "ftp://example.com", "example.com", "mailto:ana@example.com"] {
            #expect(try kept([[PasteType.text: data(text)]]).clip.kind == .text, "\(text)")
        }
    }

    @Test func aLinkHasTheTitleItsAppSent() throws {
        let safari = try kept([[
            PasteType.text: data("https://example.com/"), PasteType.url: data("https://example.com/"), PasteType.urlName: data("Um exemplo"),
        ]])
        #expect(safari.clip.kind == .link)
        #expect(safari.clip.title == "Um exemplo")
        #expect(types(safari) == [[PasteType.url, PasteType.urlName, PasteType.text]])
        #expect(!safari.clip.hasFormatting)

        // The title in the place of the address, and only the address.
        #expect(try kept([[PasteType.text: data("Um exemplo"), PasteType.url: data("https://example.com/"), PasteType.urlName: data("Um exemplo")]]).clip.text == "https://example.com/")
        #expect(try kept([[PasteType.url: data("https://example.com/")]]).clip.kind == .link)
    }

    @Test func aLinkHasTheTitleOfItsFormatting() throws {
        let named = try kept([[PasteType.text: data("https://example.com/"), PasteType.html: data("<meta charset='utf-8'><a href=\"https://example.com/\">Plano &amp; prazos</a>")]])
        #expect(named.clip.title == "Plano & prazos")
        #expect(named.clip.hasFormatting)
        let bare = try kept([[PasteType.text: data("https://example.com/"), PasteType.html: data("<a href=\"https://example.com/\">https://example.com/</a>")]])
        #expect(bare.clip.title == nil)
        #expect(!bare.clip.hasFormatting)
    }

    @Test func wordsThatCarryAnAddressAreStillText() throws {
        #expect(try kept([[PasteType.text: data("Leia o plano antes"), PasteType.url: data("https://example.com/")]]).clip.kind == .text)
    }

    // MARK: Colours

    @Test(arguments: [("#b7b3f5", "#B7B3F5"), ("#FFF", "#FFFFFF"), ("#0af", "#00AAFF"), ("#333", "#333333"), (" #112233\n", "#112233")])
    func aColourIsWrittenAlone(text: String, hex: String) throws {
        let result = try kept([[PasteType.text: data(text)]])
        #expect(result.clip.kind == .color)
        #expect(result.clip.text == hex)
    }

    @Test(arguments: ["#482", "#12345", "#abcdefg", "#1122334", "cor #fff", "fff", "#"]) func otherThingsWithANumberSignAreText(text: String) throws {
        #expect(try kept([[PasteType.text: data(text)]]).clip.kind == .text)
    }

    @Test func aColourOfTheSystemIsWrittenAsHex() throws {
        board.copy([[PasteType.color: data("archived")]])
        board.color = PasteColor(red: 1, green: 0.5, blue: 0.02)
        guard case .kept(let result) = ClipReader.clip(from: try #require(ClipReader.read(board)), source: nil, at: date) else { Issue.record("Not kept"); return }
        #expect(result.clip.kind == .color)
        #expect(result.clip.text == "#FF8005")
        #expect(types(result) == [[PasteType.color]])
    }

    // MARK: Images

    @Test func anImageIsOneFormatWithItsSizeAndIsNotDecoded() throws {
        let result = try kept([[
            PasteType.png: samplePNG, PasteType.tiff: Data(repeating: 1, count: 50), PasteType.html: data("<img src=\"https://example.com/a.png\">"),
        ]])
        #expect(result.clip.kind == .image)
        #expect(result.clip.text.isEmpty)
        #expect(result.clip.pixelWidth == 1_200)
        #expect(result.clip.pixelHeight == 800)
        #expect(types(result) == [[PasteType.png, PasteType.html]])
        // An app may have to draw what it only promised.
        #expect(!board.reads.contains(PasteType.tiff))
    }

    @Test func anImageWithItsAddressIsAnImage() throws {
        let result = try kept([[PasteType.tiff: samplePNG, PasteType.url: data("https://example.com/a.png"), PasteType.text: data("https://example.com/a.png")]])
        #expect(result.clip.kind == .image)
        #expect(types(result) == [[PasteType.tiff, PasteType.url, PasteType.text]])
    }

    @Test func cellsOfASpreadsheetAreTextAndNotTheirDrawing() throws {
        let result = try kept([[
            PasteType.text: data("Mês\tTotal\nMaio\t12"), PasteType.png: samplePNG, PasteType.pdf: data("%PDF"),
            PasteType.html: data("<table><tr><td>Mês</td><td>Total</td></tr><tr><td>Maio</td><td>12</td></tr></table>"),
        ]])
        #expect(result.clip.kind == .text)
        #expect(result.clip.hasFormatting)
        #expect(types(result) == [[PasteType.html, PasteType.text]])
        #expect(!board.reads.contains(PasteType.png))
    }

    @Test func aDrawingWithoutPixelsIsAnImageToo() throws {
        let result = try kept([[PasteType.pdf: data("%PDF-1.7")]])
        #expect(result.clip.kind == .image)
        #expect(result.clip.pixelWidth == nil)
    }

    @Test func aLooseImageIsWrittenSmaller() throws {
        let loose = Data(repeating: 3, count: ClipReader.Limit.looseImage + 1)
        let result = try kept([[PasteType.tiff: loose]], compress: { _ in samplePNG })
        #expect(types(result) == [[PasteType.png]])
        #expect(result.clip.pixelWidth == 1_200)
        #expect(result.clip.byteCount == samplePNG.count)
        // When that does not work it stays as it was.
        #expect(types(try kept([[PasteType.tiff: loose]])) == [[PasteType.tiff]])
    }

    @Test func anImageOverTheLimitIsRefusedAndAHeavyDrawingIsLeftBehind() throws {
        guard case .tooLarge = try read([[PasteType.png: Data(repeating: 1, count: ClipReader.Limit.image + 1)]]) else { Issue.record("Kept"); return }
        #expect(types(try kept([[PasteType.png: samplePNG, PasteType.pdf: Data(repeating: 1, count: ClipReader.Limit.image)]])) == [[PasteType.png]])
    }

    // MARK: Files

    @Test func filesArePathsWhateverIconComesAlong() throws {
        let result = try kept([
            [PasteType.file: data("file:///Users/ana/Fotos%20de%20maio/"), PasteType.text: data("Fotos de maio"), PasteType.tiff: samplePNG, "com.apple.icns": data("i")],
            [PasteType.file: data("file:///Users/ana/plano.pdf"), PasteType.text: data("plano.pdf"), PasteType.tiff: samplePNG],
        ])
        #expect(result.clip.kind == .files)
        #expect(result.clip.fileURLs.map(\.path) == ["/Users/ana/Fotos de maio", "/Users/ana/plano.pdf"])
        #expect(types(result) == [[PasteType.file, PasteType.text], [PasteType.file, PasteType.text]])
        #expect(!board.reads.contains(PasteType.tiff))
    }

    @Test func anImageWithAFileThatWillBeGoneIsAnImage() throws {
        let lent = try kept([[PasteType.file: data("file:///var/folders/x7/abc/T/captura.png"), PasteType.png: samplePNG]])
        #expect(lent.clip.kind == .image)
        let own = try kept([[PasteType.file: data("file:///Users/ana/Desktop/captura.png"), PasteType.png: samplePNG]])
        #expect(own.clip.kind == .files)
    }

    @Test func tooManyThingsAreRefusedBeforeAnyIsRead() {
        board.copy((0...ClipReader.Limit.items).map { [PasteType.file: data("file:///tmp/\($0)")] })
        #expect(ClipReader.read(board) == nil)
        #expect(board.reads.isEmpty)
    }

    /// The guard looks at all of it, titles included.
    @Test func theGuardGetsEverythingThatIsSaid() throws {
        let link = try kept([[PasteType.text: data("https://example.com/"), PasteType.urlName: data("senha: abacate77")]])
        #expect(link.words.contains("abacate77"))
    }
}
