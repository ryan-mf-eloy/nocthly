import Foundation
import NocthlyCore

/// The slides of a .pptx in their order, each with its title, its text, its tables and the notes of who presents.
struct Presentation {
    struct Slide {
        var title = ""
        var blocks: [String] = []
        var notes = ""
        var isHidden = false
        /// Parts of the package, for a slide that is only a picture.
        var pictures: [String] = []
    }

    private struct Shape {
        var kind: String?
        var paragraphs: [String] = []
    }

    let slideParts: [String]

    /// Only the order of the slides, which is quick.
    init(_ package: inout OfficePackage) throws {
        let main = try package.mainPart("ppt/presentation.xml")
        let links = try package.links(of: main)
        guard var xml = try package.xml(main) else { throw FileReadingError.damaged }
        var parts: [String] = []
        while let piece = try xml.next() {
            if case .start(let element) = piece, element.name == "sldId", let link = element["r:id"].flatMap({ links[$0] }) { parts.append(link.target) }
        }
        slideParts = parts
    }

    func slide(_ part: String, in package: inout OfficePackage) throws -> Slide? {
        guard var xml = try package.xml(part) else { return nil }
        var slide = try Self.read(&xml)
        let links = try package.links(of: part)
        if let notes = links.values.first(where: { $0.type.hasSuffix("/notesSlide") }), var xml = try package.xml(notes.target) {
            slide.notes = try Self.notes(in: &xml)
        }
        slide.pictures = links.values.filter { $0.type.hasSuffix("/image") }.map(\.target).sorted()
        return slide
    }

    // MARK: Text

    private static let decoration: Set<String> = ["sldNum", "dt", "ftr", "hdr", "sldImg"]

    private static func read(_ xml: inout XMLReader) throws -> Slide {
        var slide = Slide()
        try readShapes(&xml, isHidden: { slide.isHidden = $0 }) { shape in
            guard !shape.paragraphs.isEmpty, !decoration.contains(shape.kind ?? "") else { return }
            if slide.title.isEmpty, shape.kind == "title" || shape.kind == "ctrTitle" {
                slide.title = shape.paragraphs.joined(separator: " ")
            } else {
                slide.blocks.append(shape.paragraphs.joined(separator: "\n"))
            }
        } onTable: { slide.blocks.append(MarkdownTable.text($0)) }
        return slide
    }

    private static func notes(in xml: inout XMLReader) throws -> String {
        var notes: [String] = []
        try readShapes(&xml, isHidden: { _ in }) { if $0.kind == "body" { notes += $0.paragraphs } } onTable: { _ in }
        return notes.joined(separator: "\n")
    }

    private static func readShapes(
        _ xml: inout XMLReader, isHidden: (Bool) -> Void, onShape: (Shape) -> Void, onTable: ([[String]]) -> Void
    ) throws {
        var shape = Shape(), paragraph = "", isText = false, indent = 0, size = 0
        var rows: [[String]] = [], row: [String] = [], isTable = false, isPicture = false
        while let piece = try xml.next() {
            guard size < ReadingLimits.characters else { return }
            switch piece {
            case .text(let words):
                if isText {
                    paragraph += words
                    size += words.utf8.count
                }
            case .start(let element):
                switch element.name {
                case "Fallback": try xml.skipElement()
                case "sld": isHidden(element["show"] == "0" || element["show"] == "false")
                case "sp": shape = Shape()
                case "pic": isPicture = true
                // A place without a type is for content.
                case "ph": shape.kind = element["type"] ?? "content"
                case "cNvPr":
                    if isPicture, let words = element["descr"]?.split(whereSeparator: \.isWhitespace), !words.isEmpty { onShape(Shape(paragraphs: ["[image: \(words.joined(separator: " "))]"])) }
                case "p":
                    paragraph = ""
                    indent = 0
                case "pPr": indent = min(max(element["lvl"].flatMap(Int.init) ?? 0, 0), 8)
                case "t": isText = true
                case "br": paragraph += "\n"
                case "tbl":
                    isTable = true
                    rows = []
                case "tr": row = []
                case "tc": shape = Shape()
                default: break
                }
            case .end(let name):
                switch name {
                case "t": isText = false
                case "p":
                    let words = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !words.isEmpty { shape.paragraphs.append(String(repeating: "  ", count: indent) + (indent > 0 ? "- " : "") + words) }
                case "tc": row.append(shape.paragraphs.joined(separator: " "))
                case "tr": rows.append(row)
                case "tbl":
                    onTable(rows)
                    isTable = false
                    shape = Shape()
                case "sp": if !isTable { onShape(shape) }
                case "pic": isPicture = false
                default: break
                }
            }
        }
    }
}
