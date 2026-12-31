import Foundation
import NocthlyCore

/// The sheets of an .xlsx as tables, with the values Excel last calculated and dates as dates.
struct Workbook {
    struct Sheet: Hashable {
        var name: String
        var isHidden: Bool
        var part: String
    }

    let sheets: [Sheet]
    private(set) var isPartial = false
    private let startsIn1904: Bool
    private var strings: [String] = []
    private var formats: [NumberFormat] = []

    /// Wider tables are data for a program, and nobody asks about their last columns.
    private static let maximumColumns = 200

    /// Only the list of sheets, which is quick.
    init(_ package: inout OfficePackage) throws {
        let main = try package.mainPart("xl/workbook.xml")
        let links = try package.links(of: main)
        guard var xml = try package.xml(main) else { throw FileReadingError.damaged }
        var sheets: [Sheet] = [], startsIn1904 = false
        while let piece = try xml.next() {
            guard case .start(let element) = piece else { continue }
            if element.name == "workbookPr" { startsIn1904 = ["1", "true"].contains(element["date1904"]) }
            if element.name == "sheet", let link = element["r:id"].flatMap({ links[$0] }), link.type.hasSuffix("/worksheet") {
                sheets.append(Sheet(name: element["name"] ?? "", isHidden: element["state"].map { $0 != "visible" } ?? false, part: link.target))
            }
        }
        self.sheets = sheets
        self.startsIn1904 = startsIn1904
        strings = []
    }

    mutating func text(in package: inout OfficePackage) throws -> String {
        strings = try Self.sharedStrings(in: &package)
        formats = try NumberFormat.formats(in: &package)
        var sections: [String] = [], size = 0
        for sheet in sheets {
            guard size < ReadingLimits.characters else {
                isPartial = true
                break
            }
            guard var xml = try package.xml(sheet.part) else { continue }
            let table = try table(&xml, limit: ReadingLimits.characters - size)
            guard !table.isEmpty else { continue }
            sections.append("## Sheet: \(sheet.name)\(sheet.isHidden ? " (hidden)" : "")\n\n\(table)")
            size += table.utf8.count
        }
        if package.isPartial { isPartial = true }
        return sections.joined(separator: "\n\n")
    }

    // MARK: Cells

    private mutating func table(_ xml: inout XMLReader, limit: Int) throws -> String {
        var rows: [[Int: String]] = [], row: [Int: String] = [:], used = Set<Int>(), size = 0
        var column = -1, type = "", style = 0, value = "", isValue = false
        reading: while let piece = try xml.next() {
            switch piece {
            case .start(let element):
                switch element.name {
                case "row":
                    row = [:]
                    column = -1
                case "c":
                    column = element["r"].flatMap(Self.column) ?? column + 1
                    type = element["t"] ?? "n"
                    style = element["s"].flatMap(Int.init) ?? 0
                    value = ""
                case "v", "t": isValue = true
                case "rPh": try xml.skipElement()
                default: break
                }
            case .text(let text): if isValue { value += text }
            case .end(let name):
                switch name {
                case "v", "t": isValue = false
                case "c":
                    let shown = shown(value, type: type, style: style).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !shown.isEmpty else { continue }
                    guard used.contains(column) || used.count < Self.maximumColumns else {
                        isPartial = true
                        continue
                    }
                    used.insert(column)
                    row[column] = String(shown.prefix(limit))
                    size += shown.utf8.count + 3
                    // One row alone can point many times to the same long text.
                    if size > limit {
                        isPartial = true
                        rows.append(row)
                        break reading
                    }
                case "row":
                    if !row.isEmpty { rows.append(row) }
                    // The empty cells of a wide table count too.
                    size += used.count * 3
                    if size > limit {
                        isPartial = true
                        break reading
                    }
                case "sheetData": break reading
                default: break
                }
            }
        }
        let columns = used.sorted()
        return MarkdownTable.text(rows.map { row in columns.map { row[$0] ?? "" } })
    }

    /// "BC12" is column 54.
    private static func column(_ reference: String) -> Int? {
        var column = 0
        for letter in reference.utf8.prefix(while: { (65...90).contains($0) }) {
            column = column * 26 + Int(letter) - 64
            guard column <= 16_384 else { return nil }
        }
        return column > 0 ? column - 1 : nil
    }

    private func shown(_ value: String, type: String, style: Int) -> String {
        switch type {
        case "s": Int(value).flatMap { strings.indices.contains($0) ? strings[$0] : nil } ?? ""
        case "b": value == "1" ? "TRUE" : "FALSE"
        case "n":
            Double(value).map { number in
                (formats.indices.contains(style) ? formats[style] : .general).text(number, startsIn1904: startsIn1904)
            } ?? value
        default: value
        }
    }

    private static func sharedStrings(in package: inout OfficePackage) throws -> [String] {
        guard var xml = try package.xml("xl/sharedStrings.xml") else { return [] }
        var strings: [String] = [], text = "", isText = false
        while let piece = try xml.next() {
            switch piece {
            case .start(let element):
                if element.name == "si" { text = "" }
                if element.name == "t" { isText = true }
                // How a Japanese word is read, beside the word.
                if element.name == "rPh" { try xml.skipElement() }
            case .text(let words): if isText { text += words }
            case .end(let name):
                if name == "t" { isText = false }
                if name == "si" { strings.append(text) }
            }
        }
        return strings
    }
}

/// What a number stands for. Excel keeps a date as the days since 1900 and only its format tells.
enum NumberFormat: Hashable {
    case general, percent, date, time, dateTime

    func text(_ number: Double, startsIn1904: Bool) -> String {
        switch self {
        case .general: return Self.plain(number)
        case .percent: return Self.plain((number * 1_000_000).rounded() / 10_000) + "%"
        case .date, .time, .dateTime:
            guard number >= 0, number < 2_958_466 else { return Self.plain(number) }
            // Excel believes that 1900 was a leap year, so its days are one too many since March of it.
            let days = startsIn1904 ? number + 1462 : number < 60 ? number + 1 : number
            let seconds = ((days - 25_569) * 86_400).rounded()
            let format = Date.ISO8601FormatStyle(timeZone: .gmt)
            let date = Date(timeIntervalSince1970: seconds)
            let day = date.formatted(format.year().month().day()), hour = String(date.formatted(format.time(includingFractionalSeconds: false)).prefix(5))
            // A cell with a date alone may have a format with hours, and the other way round.
            if self == .time || number < 1 { return hour }
            return self == .date || number == number.rounded() ? day : "\(day) \(hour)"
        }
    }

    /// Without the digits that only come from how computers keep numbers: 0.1 + 0.2 is 0.3.
    private static func plain(_ number: Double) -> String {
        if number == number.rounded(), abs(number) < 1e15 { return String(Int(number)) }
        return String(Double(String(format: "%.15g", number)) ?? number)
    }

    /// One for each style of the workbook, by its place.
    static func formats(in package: inout OfficePackage) throws -> [NumberFormat] {
        guard var xml = try package.xml("xl/styles.xml") else { return [] }
        var custom: [Int: String] = [:], formats: [NumberFormat] = [], isCells = false
        while let piece = try xml.next() {
            switch piece {
            case .start(let element):
                switch element.name {
                case "numFmt": if let id = element["numFmtId"].flatMap(Int.init) { custom[id] = element["formatCode"] }
                case "cellXfs": isCells = true
                case "xf" where isCells:
                    let id = element["numFmtId"].flatMap(Int.init) ?? 0
                    formats.append(custom[id].map(Self.init(code:)) ?? Self.init(builtIn: id))
                default: break
                }
            case .end(let name): if name == "cellXfs" { return formats }
            case .text: break
            }
        }
        return formats
    }

    private init(builtIn id: Int) {
        self = switch id {
        case 9, 10: .percent
        case 14...17, 27...31, 34...36, 50...58: .date
        case 18...21, 32, 33, 45...47: .time
        case 22: .dateTime
        default: .general
        }
    }

    init(code: String) {
        // The first section is for positive numbers. Colours, currencies and words are not part of the pattern.
        var pattern = "", isQuoted = false, isBracketed = false, isEscaped = false
        for character in code.lowercased() {
            if isEscaped { isEscaped = false } else if character == "\\" || character == "_" || character == "*" { isEscaped = true }
            else if character == "\"" { isQuoted.toggle() } else if isQuoted { continue }
            else if character == "[" { isBracketed = true } else if character == "]" { isBracketed = false }
            else if isBracketed { if character == "h" || character == "s" { pattern.append(character) } }
            else if character == ";" { break } else { pattern.append(character) }
        }
        let hasDay = pattern.contains("y") || pattern.contains("d"), hasTime = pattern.contains("h") || pattern.contains("s")
        self = switch (hasDay || (pattern.contains("m") && !hasTime), hasTime) {
        case _ where pattern.contains("general"): .general
        case (true, true): .dateTime
        case (true, false): .date
        case (false, true): .time
        default: pattern.contains("%") ? .percent : .general
        }
    }
}
