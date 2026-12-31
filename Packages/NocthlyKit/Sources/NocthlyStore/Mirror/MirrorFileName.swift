import Foundation
import NocthlyCore

/// Names of mirrored files, without the extension.
enum MirrorFileName {
    /// File systems accept 255 bytes; the rest is room for a number and the extension.
    static let maximumBytes = 200

    static func base(for body: String) -> String {
        let name = safe(PlainText(markdown: body).title)
        return name.isEmpty ? L("Nota sem título", "Untitled note") : name
    }

    /// A title as every file system takes it. It can end up empty.
    static func safe(_ title: String, maximumBytes: Int = maximumBytes) -> String {
        var name = ""
        for character in title {
            switch character {
            case "/", "\\", ":": name.append("-")
            // Not allowed on Windows and network volumes, or not allowed in Obsidian links.
            case "*", "?", "\"", "<", ">", "|", "#", "^", "[", "]": continue
            case _ where character.isWhitespace || character.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }):
                if name.last != " " { name.append(" ") }
            default: name.append(character)
            }
        }
        while name.utf8.count > maximumBytes { name.removeLast() }
        // A leading dot would hide the file. Windows rejects names that end in a dot.
        return name.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    }

    /// "Plan", "Plan 2", "Plan 3"…
    static func numbered(_ base: String) -> some Sequence<String> {
        (1...).lazy.map { $0 == 1 ? base : "\(base) \($0)" }
    }

    /// Whether `name` is `base` or `base` with a number, that is, a name this app gave.
    static func isDerived(_ name: String, from base: String) -> Bool {
        guard name.hasPrefix(base) else { return false }
        let rest = name.dropFirst(base.count)
        return rest.isEmpty || (rest.first == " " && Int(rest.dropFirst()) != nil)
    }
}
