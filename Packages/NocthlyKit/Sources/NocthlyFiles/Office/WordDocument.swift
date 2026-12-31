import Foundation
import NocthlyCore

/// The text of a .docx: headings, lists, tables and notes, without what was deleted in a revision.
struct WordDocument {
    private(set) var text = ""
    /// Of the main part, in order. Only worth looking at when there is no text, as in pages that were scanned.
    private(set) var pictures: [String] = []

    private struct Paragraph {
        var text = "", style = "", level: Int?
        var isListItem = false, indent = 0
    }

    private struct Table { var rows: [[String]] = [], row: [String] = [], cell = "" }

    private var levels: [String: Int] = [:]
    private var tables: [Table] = []
    private var wasListItem = false

    init(_ package: inout OfficePackage) throws {
        let main = try package.mainPart("word/document.xml")
        levels = try Self.headingLevels(in: &package)
        guard var xml = try package.xml(main) else { throw FileReadingError.damaged }
        try read(&xml)
        let links = try package.links(of: main)
        for kind in ["footnotes", "endnotes"] {
            guard let link = links.values.first(where: { $0.type.hasSuffix("/" + kind) }), var xml = try package.xml(link.target) else { continue }
            let mark = kind == "endnotes" ? "e" : ""
            for (id, note) in try Self.notes(in: &xml) where !note.isEmpty { add("[^\(mark)\(id)]: \(note)") }
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        pictures = links.values.filter { $0.type.hasSuffix("/image") }.map(\.target)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Pages, as Word counted them the last time it saved the file.
    static func pageCount(in package: inout OfficePackage) -> Int? {
        guard var xml = try? package.xml("docProps/app.xml") else { return nil }
        while let piece = try? xml.next() {
            if case .start(let element) = piece, element.name == "Pages", case .text(let count)? = try? xml.next() { return Int(count).flatMap { $0 > 0 ? $0 : nil } }
        }
        return nil
    }

    // MARK: Text

    private mutating func read(_ xml: inout XMLReader) throws {
        var paragraphs: [Paragraph] = [], isText = false, isProperties = false
        while let piece = try xml.next() {
            guard text.utf8.count < ReadingLimits.characters else { return }
            switch piece {
            case .text(let words):
                if isText, !paragraphs.isEmpty { paragraphs[paragraphs.count - 1].text += words }
            case .start(let element):
                switch element.name {
                // What moved is read where it is now, and the second copy of a drawing is for older programs.
                case "moveFrom", "Fallback": try xml.skipElement()
                // A text box has paragraphs inside a paragraph.
                case "p": paragraphs.append(Paragraph())
                case "pPr": isProperties = true
                case "t": isText = true
                case "tbl": tables.append(Table())
                case "tr": if !tables.isEmpty { tables[tables.count - 1].row = [] }
                case "tc": if !tables.isEmpty { tables[tables.count - 1].cell = "" }
                default:
                    guard let last = paragraphs.indices.last else { continue }
                    Self.apply(element, isProperties: isProperties, to: &paragraphs[last])
                }
            case .end(let name):
                switch name {
                case "t": isText = false
                case "pPr": isProperties = false
                case "p": if let paragraph = paragraphs.popLast() { finish(paragraph) }
                case "tc": if !tables.isEmpty { tables[tables.count - 1].row.append(tables[tables.count - 1].cell) }
                case "tr": if !tables.isEmpty { tables[tables.count - 1].rows.append(tables[tables.count - 1].row) }
                case "tbl": if let table = tables.popLast() { finish(table) }
                default: break
                }
            }
        }
    }

    private static func apply(_ element: XMLReader.Element, isProperties: Bool, to paragraph: inout Paragraph) {
        switch (element.name, isProperties) {
        case ("pStyle", true): paragraph.style = element["val"] ?? ""
        case ("outlineLvl", true): paragraph.level = element["val"].flatMap(Int.init)
        case ("numId", true): paragraph.isListItem = element["val"] != "0"
        case ("ilvl", true): paragraph.indent = min(max(element["val"].flatMap(Int.init) ?? 0, 0), 8)
        case ("tab", false): paragraph.text += "\t"
        case ("br", false), ("cr", false): paragraph.text += "\n"
        case ("noBreakHyphen", false): paragraph.text += "-"
        case ("footnoteReference", false): paragraph.text += "[^\(element["id"] ?? "")]"
        case ("endnoteReference", false): paragraph.text += "[^e\(element["id"] ?? "")]"
        case ("docPr", false):
            if let words = element["descr"]?.split(whereSeparator: \.isWhitespace), !words.isEmpty { paragraph.text += "[image: \(words.joined(separator: " "))]" }
        default: break
        }
    }

    private mutating func finish(_ paragraph: Paragraph) {
        let words = paragraph.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        let level = paragraph.level ?? levels[paragraph.style]
        if !tables.isEmpty {
            let cell = tables[tables.count - 1].cell
            tables[tables.count - 1].cell = cell.isEmpty ? words : cell + "\n" + words
        } else if let level, (0..<9).contains(level) {
            add(String(repeating: "#", count: min(level + 1, 6)) + " " + words.replacingOccurrences(of: "\n", with: " "))
        } else if paragraph.isListItem {
            add(String(repeating: "  ", count: paragraph.indent) + "- " + words, isListItem: true)
        } else {
            add(words)
        }
    }

    private mutating func finish(_ table: Table) {
        // One cell is a box around a text, not a table.
        let isBox = table.rows.count == 1 && table.rows[0].count == 1
        let words = isBox ? table.rows[0][0] : MarkdownTable.text(table.rows)
        guard !tables.isEmpty else { return add(words) }
        let inner = isBox ? words : table.rows.map { $0.filter { !$0.isEmpty }.joined(separator: ", ") }.joined(separator: "; ")
        let cell = tables[tables.count - 1].cell
        tables[tables.count - 1].cell = cell.isEmpty ? inner : cell + "\n" + inner
    }

    private mutating func add(_ block: String, isListItem: Bool = false) {
        guard !block.isEmpty else { return }
        if !text.isEmpty { text += isListItem && wasListItem ? "\n" : "\n\n" }
        text += block
        wasListItem = isListItem
    }

    // MARK: Other parts

    /// Word keeps the English names of its own styles in every language.
    private static func headingLevels(in package: inout OfficePackage) throws -> [String: Int] {
        guard var xml = try package.xml("word/styles.xml") else { return [:] }
        var levels: [String: Int] = [:], id: String?
        while let piece = try xml.next() {
            guard case .start(let element) = piece else { continue }
            switch element.name {
            case "style": id = element["type"] == "paragraph" ? element["styleId"] : nil
            case "name":
                guard let id, let name = element["val"]?.lowercased() else { continue }
                if name == "title" { levels[id] = 0 }
                if name.hasPrefix("heading "), let level = Int(name.dropFirst(8)) { levels[id] = level - 1 }
            case "outlineLvl":
                if let id, let level = element["val"].flatMap(Int.init) { levels[id] = level }
            default: continue
            }
        }
        return levels
    }

    private static func notes(in xml: inout XMLReader) throws -> [(id: String, text: String)] {
        var notes: [(id: String, text: String)] = [], isText = false
        while let piece = try xml.next() {
            switch piece {
            case .start(let element):
                switch element.name {
                // The ones with a type are only the lines that separate the notes from the page.
                case "footnote", "endnote":
                    if element["type"] == nil || element["type"] == "normal" { notes.append((element["id"] ?? "", "")) } else { try xml.skipElement() }
                case "moveFrom", "Fallback": try xml.skipElement()
                case "t": isText = true
                case "p": if let last = notes.indices.last, !notes[last].text.isEmpty { notes[last].text += " " }
                default: break
                }
            case .text(let words): if isText, let last = notes.indices.last { notes[last].text += words }
            case .end(let name): if name == "t" { isText = false }
            }
        }
        return notes.map { ($0.id, $0.text.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
}
