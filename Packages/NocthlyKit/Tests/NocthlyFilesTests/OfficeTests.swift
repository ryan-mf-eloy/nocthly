import Foundation
import NocthlyCore
import Testing
@testable import NocthlyFiles

struct OfficeTests {
    private func word(_ data: Data) throws -> WordDocument {
        var package = try OfficePackage(data, pace: Pace())
        return try WordDocument(&package)
    }

    private func paragraph(_ text: String, _ properties: String = "") -> String {
        "<w:p><w:pPr>\(properties)</w:pPr><w:r><w:t xml:space=\"preserve\">\(text)</w:t></w:r></w:p>"
    }

    // MARK: Word

    @Test func readsHeadingsListsAndTables() throws {
        let styles = """
            <w:styles><w:style w:type="paragraph" w:styleId="Ttulo2"><w:name w:val="heading 2"/></w:style>
            <w:style w:type="paragraph" w:styleId="Meu"><w:name w:val="Meu"/><w:pPr><w:outlineLvl w:val="0"/></w:pPr></w:style></w:styles>
            """
        let list = "<w:numPr><w:ilvl w:val=\"%\"/><w:numId w:val=\"3\"/></w:numPr>"
        let cell = { (text: String) in "<w:tc>\(paragraph(text))</w:tc>" }
        let document = try word(Office.word(
            paragraph("Proposta", "<w:pStyle w:val=\"Meu\"/>") + paragraph("Preço &amp; prazo", "<w:pStyle w:val=\"Ttulo2\"/>")
                + "<w:p><w:pPr><w:tabs><w:tab w:val=\"left\"/></w:tabs></w:pPr><w:r><w:t>Um</w:t><w:tab/><w:t>dois</w:t></w:r></w:p>"
                + paragraph("primeiro", list.replacing("%", with: "0")) + paragraph("dentro", list.replacing("%", with: "1"))
                + "<w:tbl><w:tr>\(cell("Item"))\(cell("Valor"))</w:tr><w:tr>\(cell("A|B"))\(cell("10"))</w:tr></w:tbl>",
            extra: ["word/styles.xml": styles]
        ))
        #expect(document.text == """
            # Proposta

            ## Preço & prazo

            Um\tdois

            - primeiro
              - dentro

            | Item | Valor |
            | --- | --- |
            | A\\|B | 10 |
            """)
    }

    @Test func leavesOutWhatIsNoLongerInTheText() throws {
        let document = try word(Office.word("""
            <w:p><w:del><w:r><w:delText>deleted</w:delText></w:r></w:del><w:moveFrom><w:r><w:t>moved</w:t></w:r></w:moveFrom><w:r><w:t>kept</w:t></w:r></w:p>
            <w:p><mc:AlternateContent><mc:Choice><w:r><w:t>new</w:t></w:r></mc:Choice><mc:Fallback><w:r><w:t>old</w:t></w:r></mc:Fallback></mc:AlternateContent></w:p>
            """))
        #expect(document.text == "kept\n\nnew")
    }

    @Test func bringsTheNotesOfThePage() throws {
        let document = try word(Office.word("<w:p><w:r><w:t>Fact</w:t><w:footnoteReference w:id=\"2\"/></w:r></w:p>", extra: [
            "word/_rels/document.xml.rels": Office.links([("rId1", "footnotes", "footnotes.xml")]),
            "word/footnotes.xml": "<w:footnotes><w:footnote w:type=\"separator\" w:id=\"0\"><w:p><w:r><w:t>x</w:t></w:r></w:p></w:footnote><w:footnote w:id=\"2\"><w:p><w:r><w:t> Source</w:t></w:r></w:p></w:footnote></w:footnotes>",
        ]))
        #expect(document.text == "Fact[^2]\n\n[^2]: Source")
    }

    // MARK: Hostile XML

    /// Entities that multiply, or that name a file, need a DOCTYPE, which no Office file may have.
    @Test func refusesDeclaredEntities() throws {
        let bomb = "<!DOCTYPE x [<!ENTITY a \"aaaa\"><!ENTITY b \"&a;&a;&a;\"><!ENTITY c SYSTEM \"file:///etc/passwd\">]><w:document><w:body><w:p><w:r><w:t>&b;&c;</w:t></w:r></w:p></w:body></w:document>"
        #expect(throws: FileReadingError.damaged) { try word(ZipBuilder(["word/document.xml": bomb]).data) }
        // An unknown name without one is only text.
        #expect(try word(Office.word(paragraph("&c; &#x41;&#66;"))).text == "&c; AB")
    }

    @Test func aDocumentThatWasCutGivesWhatItHas() throws {
        let whole = "<w:document><w:body>" + paragraph("one") + paragraph("two")
        #expect(try word(ZipBuilder(["word/document.xml": whole]).data).text == "one\n\ntwo")
        #expect(try word(ZipBuilder(["word/document.xml": whole + "<w:p><w:r><w:t a=\"unclosed"]).data).text == "one\n\ntwo")
    }

    @Test func linksOutsideTheFileAreNotFollowed() throws {
        var package = try OfficePackage(ZipBuilder([
            "word/_rels/document.xml.rels": "<Relationships><Relationship Id=\"a\" Type=\"t/image\" Target=\"http://example.com/x.png\" TargetMode=\"External\"/><Relationship Id=\"b\" Type=\"t/image\" Target=\"../../media/../media/x.png\"/><Relationship Id=\"c\" Type=\"t/image\" Target=\"/word/y.png\"/></Relationships>",
        ]).data, pace: Pace())
        #expect(try package.links(of: "word/document.xml").mapValues(\.target) == ["b": "media/x.png", "c": "word/y.png"])
    }

    // MARK: Excel

    private func workbook(sheets: [(name: String, state: String, xml: String)], shared: String = "", styles: String = "", properties: String = "") -> Data {
        var parts = [
            "xl/workbook.xml": "<workbook><workbookPr \(properties)/><sheets>" + sheets.enumerated().map { "<sheet name=\"\($1.name)\" sheetId=\"\($0)\" \($1.state) r:id=\"rId\($0)\"/>" }.joined() + "</sheets></workbook>",
            "xl/_rels/workbook.xml.rels": Office.links(sheets.indices.map { ("rId\($0)", "worksheet", "worksheets/sheet\($0).xml") }),
        ]
        for (index, sheet) in sheets.enumerated() { parts["xl/worksheets/sheet\(index).xml"] = "<x:worksheet><x:sheetData>\(sheet.xml)</x:sheetData></x:worksheet>" }
        if !shared.isEmpty { parts["xl/sharedStrings.xml"] = shared }
        if !styles.isEmpty { parts["xl/styles.xml"] = styles }
        return ZipBuilder(parts).data
    }

    private func text(_ data: Data) throws -> (text: String, isPartial: Bool) {
        var package = try OfficePackage(data, pace: Pace())
        var workbook = try Workbook(&package)
        return (try workbook.text(in: &package), workbook.isPartial)
    }

    @Test func sheetsBecomeTables() throws {
        let styles = """
            <styleSheet><numFmts><numFmt numFmtId="164" formatCode="[$-416]dd\\ &quot;de&quot;\\ mmm;@"/></numFmts><cellStyleXfs><xf numFmtId="14"/></cellStyleXfs>
            <cellXfs><xf numFmtId="0"/><xf numFmtId="164"/><xf numFmtId="10"/><xf numFmtId="22"/></cellXfs></styleSheet>
            """
        let first = """
            <x:row r="2"><x:c r="B2" t="s"><x:v>0</x:v></x:c><x:c r="D2" t="inlineStr"><x:is><x:t>Data</x:t></x:is></x:c><x:c r="E2" t="str"><x:v>%</x:v></x:c></x:row>
            <x:row r="3"/>
            <x:row r="9"><x:c r="B9" t="s"><x:v>1</x:v></x:c><x:c r="D9" s="1"><x:v>46112</x:v></x:c><x:c r="E9" s="2"><x:f>A1</x:f><x:v>0.125</x:v></x:c></x:row>
            <x:row><x:c><x:v>0.30000000000000004</x:v></x:c><x:c t="b"><x:v>1</x:v></x:c><x:c t="e"><x:v>#DIV/0!</x:v></x:c><x:c s="3"><x:v>46112.75</x:v></x:c></x:row>
            """
        let data = workbook(sheets: [("Vendas", "", first), ("Vazia", "", ""), ("Antiga", "state=\"hidden\"", "<x:row><x:c><x:v>12</x:v></x:c></x:row>")],
                            shared: "<sst><si><t>Cliente</t></si><si><r><t>Ana </t></r><r><t>Lima</t></r><rPh><t>x</t></rPh></si></sst>", styles: styles)
        let read = try text(data)
        #expect(read.text == """
            ## Sheet: Vendas

            |  | Cliente |  | Data | % |
            | --- | --- | --- | --- | --- |
            |  | Ana Lima |  | 2026-03-31 | 12.5% |
            | 0.3 | TRUE | #DIV/0! | 2026-03-31 18:00 |  |

            ## Sheet: Antiga (hidden)

            | 12 |
            | --- |
            """)
        #expect(!read.isPartial)
    }

    /// One long text that every cell of the first row shows again.
    @Test func aLongTextIsNotRepeatedForever() throws {
        let row = "<x:row>" + String(repeating: "<x:c t=\"s\"><x:v>0</x:v></x:c>", count: 200) + "</x:row>"
        let read = try text(workbook(sheets: [("S", "", row)], shared: "<sst><si><t>\(String(repeating: "a", count: 200_000))</t></si></sst>"))
        #expect(read.isPartial)
        #expect(read.text.utf8.count < 2 * ReadingLimits.characters)
    }

    @Test func aCellFarAwayCostsNothing() throws {
        let rows = (1...50).map { "<x:row r=\"\($0)\"><x:c r=\"A\($0)\"><x:v>\($0)</x:v></x:c><x:c r=\"XFD\($0)\"><x:v>1</x:v></x:c></x:row>" }.joined()
        #expect(try text(workbook(sheets: [("S", "", rows)])).text.utf8.count < 1000)
        // Each row in columns of its own is a table nobody made by hand.
        let spread = (0..<900).map { index in
            let letters = "\(Character(UnicodeScalar(UInt8(65 + index / 26 / 26 % 26))))\(Character(UnicodeScalar(UInt8(65 + index / 26 % 26))))\(Character(UnicodeScalar(UInt8(65 + index % 26))))"
            return "<x:row><x:c r=\"\(letters)1\"><x:v>1</x:v></x:c></x:row>"
        }.joined()
        let read = try text(workbook(sheets: [("S", "", spread)]))
        #expect(read.isPartial)
        #expect(read.text.utf8.count < 400_000)
    }

    @Test(arguments: [
        ("General", NumberFormat.general), ("0.00%", .percent), ("dd/mm/yyyy", .date), ("mmm-yy", .date), ("h:mm:ss", .time), ("[h]:mm", .time),
        ("yyyy-mm-dd hh:mm", .dateTime), ("\"day\" 0", .general), ("[Red]#,##0.00;-#,##0.00", .general), ("R$\\ #,##0", .general), ("_-* #,##0_-", .general),
    ])
    func tellsDatesFromNumbers(_ code: String, _ format: NumberFormat) { #expect(NumberFormat(code: code) == format) }

    @Test func countsTheDaysAsExcelDoes() {
        #expect(NumberFormat.date.text(1, startsIn1904: false) == "1900-01-01")
        #expect(NumberFormat.date.text(61, startsIn1904: false) == "1900-03-01")
        #expect(NumberFormat.date.text(0, startsIn1904: true) == "00:00")
        #expect(NumberFormat.date.text(1, startsIn1904: true) == "1904-01-02")
        #expect(NumberFormat.time.text(0.5, startsIn1904: false) == "12:00")
        #expect(NumberFormat.date.text(-3, startsIn1904: false) == "-3")
        #expect(NumberFormat.general.text(1e300, startsIn1904: false) == "1e+300")
    }

    // MARK: PowerPoint

    @Test func slidesKeepTheirOrderAndNotes() async throws {
        let shape = { (kind: String, text: String) in "<p:sp><p:nvPr><p:ph type=\"\(kind)\"/></p:nvPr><p:txBody>\(text)</p:txBody></p:sp>" }
        let line = { (text: String, level: Int) in "<a:p><a:pPr lvl=\"\(level)\"/><a:r><a:t>\(text)</a:t></a:r></a:p>" }
        let folder = try TemporaryFolder()
        let file = try folder.write(ZipBuilder([
            "ppt/presentation.xml": "<p:presentation><p:sldIdLst><p:sldId id=\"256\" r:id=\"rId9\"/><p:sldId id=\"257\" r:id=\"rId2\"/><p:sldId id=\"258\" r:id=\"rId3\"/></p:sldIdLst></p:presentation>",
            "ppt/_rels/presentation.xml.rels": Office.links([("rId2", "slide", "slides/slide1.xml"), ("rId9", "slide", "slides/slide2.xml"), ("rId3", "slide", "slides/slide3.xml")]),
            "ppt/slides/slide1.xml": "<p:sld show=\"0\"><p:pic><p:cNvPr id=\"3\" descr=\"A lighthouse\"/></p:pic>" + shape("body", line("Second", 0)) + "</p:sld>",
            "ppt/slides/slide2.xml": "<p:sld>" + shape("body", line("Point", 0) + line("Detail", 1)) + shape("title", line("Opening", 0)) + shape("sldNum", line("1", 0))
                + "<p:graphicFrame><a:tbl><a:tr><a:tc><a:txBody>\(line("Q1", 0))</a:txBody></a:tc><a:tc><a:txBody>\(line("Q2", 0))</a:txBody></a:tc></a:tr></a:tbl></p:graphicFrame></p:sld>",
            "ppt/slides/_rels/slide2.xml.rels": Office.links([("rId1", "notesSlide", "../notesSlides/notesSlide1.xml")]),
            "ppt/notesSlides/notesSlide1.xml": "<p:notes>" + shape("body", line("Say hello", 0)) + shape("sldNum", line("1", 0)) + "</p:notes>",
            "ppt/slides/slide3.xml": "<p:sld><p:pic><p:cNvPr id=\"2\"/></p:pic></p:sld>",
            "ppt/slides/_rels/slide3.xml.rels": Office.links([("rId1", "image", "../media/image1.png")]),
            "ppt/media/image1.png": "\u{89}",
        ]).data, as: "Deck.pptx")
        let reader = FileReader()
        let described = try await reader.describe(file)
        #expect(described.kind == .slides)
        #expect(described.pageCount == 3)
        let content = try await reader.read(file)
        #expect(content.text == """
            ## Slide 1: Opening

            Point
              - Detail

            | Q1 | Q2 |
            | --- | --- |

            Notes: Say hello

            ## Slide 2 (hidden)

            [image: A lighthouse]

            Second

            ## Slide 3
            """)
    }
}
