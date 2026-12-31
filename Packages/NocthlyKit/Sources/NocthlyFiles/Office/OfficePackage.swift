import Foundation
import NocthlyCore

/// The parts of a Word, Excel or PowerPoint file. Links that lead out of the file are never followed.
struct OfficePackage {
    struct Link {
        var type: String
        var target: String
    }

    let pace: Pace
    private let archive: ZipArchive
    private var left = ReadingLimits.parts
    /// Something was larger than what is read.
    private(set) var isPartial = false

    init(_ data: Data, pace: Pace) throws {
        archive = try ZipArchive(data, pace: pace)
        self.pace = pace
    }

    func has(_ name: String) -> Bool { archive.has(name) }
    var names: [String] { archive.entries.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }

    mutating func bytes(_ name: String, limit: Int = ReadingLimits.part) throws -> [UInt8]? {
        guard let part = try archive.read(name, limit: min(limit, left)) else { return nil }
        left -= part.bytes.count
        if !part.isWhole { isPartial = true }
        return part.bytes
    }

    mutating func xml(_ name: String) throws -> XMLReader? {
        try bytes(name).map { try XMLReader($0, pace: pace) }
    }

    /// The main part, which the file itself says where it is.
    mutating func mainPart(_ usual: String) throws -> String {
        if has(usual) { return usual }
        guard let link = try links(of: "").values.first(where: { $0.type.hasSuffix("/officeDocument") }) else { throw FileReadingError.damaged }
        return link.target
    }

    /// What a part refers to, by id, as names of other parts.
    mutating func links(of part: String) throws -> [String: Link] {
        let folder = part.split(separator: "/").dropLast(), name = part.split(separator: "/").last ?? ""
        guard var xml = try xml((folder.map(String.init) + ["_rels", "\(name).rels"]).joined(separator: "/")) else { return [:] }
        var links: [String: Link] = [:]
        while let piece = try xml.next() {
            guard case .start(let element) = piece, element.name == "Relationship", element["TargetMode"] != "External",
                  let id = element["Id"], let target = element["Target"] else { continue }
            links[id] = Link(type: element["Type"] ?? "", target: Self.resolved(target, in: folder))
        }
        return links
    }

    private static func resolved(_ target: String, in folder: ArraySlice<Substring>) -> String {
        var parts = target.hasPrefix("/") ? [] : folder.map(String.init)
        for part in target.split(separator: "/") {
            switch part {
            case ".": continue
            case "..": _ = parts.popLast()
            default: parts.append(String(part))
            }
        }
        return parts.joined(separator: "/")
    }
}

/// Rows of text as a table models can read.
enum MarkdownTable {
    /// - Parameter rows: the first one is the header.
    static func text(_ rows: [[String]]) -> String {
        let width = rows.map(\.count).max() ?? 0
        guard width > 0, let header = rows.first else { return "" }
        func line(_ cells: [String]) -> String {
            let cells = cells.map(escaped) + [String](repeating: "", count: width - cells.count)
            return "| " + cells.joined(separator: " | ") + " |"
        }
        return ([line(header), "|" + String(repeating: " --- |", count: width)] + rows.dropFirst().map(line)).joined(separator: "\n")
    }

    private static func escaped(_ cell: String) -> String {
        cell.split(whereSeparator: \.isWhitespace).joined(separator: " ").replacingOccurrences(of: "|", with: "\\|")
    }
}
