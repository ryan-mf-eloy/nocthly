import Foundation
import NocthlyCore

/// A `SKILL.md`: a few fields between two lines of dashes, and then the instructions.
///
/// It reads what people write and not all of YAML: plain, quoted and folded values, and one level of `metadata`.
struct SkillFile: Hashable {
    static let fileName = "SKILL.md"

    var name: String
    var title: String?
    var about: String
    var instructions: String
    /// Every other field as it was written, so that changing the text here loses none.
    var rest: [String] = []

    init(name: String, title: String?, about: String, instructions: String) {
        self.name = name
        self.title = title
        self.about = about
        self.instructions = instructions
    }

    /// - Parameter folder: gives the name when the file does not.
    init(_ text: String, folder: String) throws {
        var lines = text.replacing("\r\n", with: "\n").components(separatedBy: "\n")
        if lines.first?.hasPrefix("\u{FEFF}") == true { lines[0].removeFirst() }
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---",
              let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) else { throw SkillProblem.noDescription }
        let fields = Self.fields(Array(lines[1..<end]))
        about = String((fields.first { $0.key == "description" }?.value ?? "").prefix(Skill.longestDescription))
        guard !about.isEmpty else { throw SkillProblem.noDescription }
        let own = Skill.name(from: fields.first { $0.key == "name" }?.value ?? "")
        name = own.isEmpty ? Skill.name(from: folder) : own
        guard !name.isEmpty else { throw SkillProblem.notASkill }
        let metadata = fields.first { $0.key == "metadata" }
        title = metadata.flatMap { field in Self.fields(Self.unindented(field.lines.dropFirst())).first { $0.key == "title" }?.value }
        rest = fields.filter { !["name", "description", "metadata"].contains($0.key) }.flatMap(\.lines)
        if let metadata {
            let others = Self.fields(Self.unindented(metadata.lines.dropFirst())).filter { $0.key != "title" }.flatMap(\.lines)
            if !others.isEmpty { rest += ["metadata:"] + others.map { "  " + $0 } }
        }
        instructions = lines[(end + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var text: String {
        var lines = ["---", "name: \(name)", "description: \(Self.quoted(about))"]
        var rest = rest
        if let title, !title.isEmpty {
            let line = "  title: \(Self.quoted(title))"
            if let place = rest.firstIndex(of: "metadata:") { rest.insert(line, at: place + 1) } else { rest += ["metadata:", line] }
        }
        lines += rest + ["---", "", instructions, ""]
        return lines.joined(separator: "\n")
    }

    // MARK: Fields

    private struct Field {
        var key: String
        var value: String
        var lines: [String]
    }

    private static func fields(_ lines: [String]) -> [Field] {
        var groups: [[String]] = []
        for line in lines {
            let isMore = line.first?.isWhitespace == true || line.allSatisfy(\.isWhitespace) || line.hasPrefix("- ")
            if isMore { if !groups.isEmpty { groups[groups.count - 1].append(line) } } else if !line.hasPrefix("#") { groups.append([line]) }
        }
        return groups.compactMap { lines in
            guard let colon = lines[0].firstIndex(of: ":") else { return nil }
            let key = lines[0][..<colon].trimmingCharacters(in: .whitespaces)
            var first = lines[0][lines[0].index(after: colon)...].trimmingCharacters(in: .whitespaces)
            let more = lines.dropFirst().map { $0.trimmingCharacters(in: .whitespaces) }
            let isLiteral = first.hasPrefix("|")
            if isLiteral || first.hasPrefix(">") { first = "" }
            let value = ([first] + more).joined(separator: isLiteral ? "\n" : " ").trimmingCharacters(in: .whitespacesAndNewlines)
            return Field(key: key, value: unquoted(value), lines: lines)
        }
    }

    private static func unindented(_ lines: ArraySlice<String>) -> [String] {
        let margin = lines.filter { !$0.allSatisfy(\.isWhitespace) }.map { $0.prefix { $0.isWhitespace }.count }.min() ?? 0
        return lines.map { String($0.dropFirst(margin)) }
    }

    private static func unquoted(_ value: String) -> String {
        guard value.count >= 2, let mark = value.first, mark == value.last, mark == "\"" || mark == "'" else { return value }
        let inside = String(value.dropFirst().dropLast())
        guard mark == "\"" else { return inside.replacing("''", with: "'") }
        return inside.replacing("\\\"", with: "\"").replacing("\\n", with: "\n").replacing("\\\\", with: "\\")
    }

    private static func quoted(_ value: String) -> String {
        "\"" + value.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"").replacing("\n", with: "\\n") + "\""
    }
}
