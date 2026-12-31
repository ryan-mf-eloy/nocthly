import Foundation

/// Tells code and commands from prose, by what is written and where it came from. A wrong guess only changes the font.
nonisolated struct CodeGuess: Hashable, Sendable {
    /// For the colours. `nil` when it is code of no language in particular.
    var language: String?

    /// Enough to tell. The rest is never read.
    private static let sample = 2_000

    init?(_ text: String, from app: String?) {
        let text = String(text.prefix(Self.sample)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.contains(where: \.isWhitespace) || text.contains("(") || text.hasPrefix("{") || text.hasPrefix("<") else { return nil }
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let first = lines.first else { return nil }

        if Self.isJSON(text) { language = "json" } else if Self.isMarkup(text) { language = "html" } else if Self.isQuery(text) {
            language = "sql"
        } else if Self.isCommand(first) {
            language = "sh"
        } else {
            let isFromEditor = app.map(Self.isEditor) ?? false
            let score = lines.reduce(0) { $0 + Self.weight(of: $1) }
            // One line of code has to look the part. In a block, half the lines do.
            let needed = max(2, lines.count)
            guard score >= (isFromEditor ? max(1, needed / 2) : needed) else { return nil }
            language = Self.language(of: text)
        }
    }

    // MARK: Whole texts

    private static func isJSON(_ text: String) -> Bool {
        guard let first = text.first, let last = text.last else { return false }
        return (first == "{" && last == "}" && text.contains("\":")) || (first == "[" && last == "]" && text.contains("{\""))
    }

    private static func isMarkup(_ text: String) -> Bool {
        guard text.hasPrefix("<"), text.dropFirst().first.map({ $0.isLetter || $0 == "!" || $0 == "?" }) == true else { return false }
        return text.contains("</") || text.contains("/>") || text.hasPrefix("<!")
    }

    private static func isQuery(_ text: String) -> Bool {
        let low = text.lowercased()
        if low.hasPrefix("select ") { return low.contains(" from ") && (text.hasPrefix("SELECT") || text.contains("*") || text.contains(";")) }
        return ["insert into ", "create table ", "delete from ", "alter table "].contains(where: low.hasPrefix)
            || (low.hasPrefix("update ") && low.contains(" set ") && text.contains("="))
    }

    private static func isCommand(_ line: String) -> Bool {
        if line.hasPrefix("#!/") || line.hasPrefix("$ ") { return true }
        let words = line.split(separator: " ")
        guard words.count > 1, let name = words.first.map(String.init) else { return false }
        if clearCommands.contains(name) { return true }
        // "make", "open" and "go" are words too: what follows has to look like an argument.
        guard commonCommands.contains(name) else { return false }
        return words.dropFirst().contains { $0.hasPrefix("-") || $0.hasPrefix("./") || $0.hasPrefix("/") || $0.hasPrefix("~/") || $0 == "." || $0 == ".." }
    }

    private static let clearCommands: Set<String> = [
        "git", "npm", "npx", "pnpm", "yarn", "brew", "docker", "kubectl", "curl", "wget", "pip", "pip3", "cargo", "sudo", "ssh", "scp", "chmod", "chown",
        "mkdir", "xcodebuild", "xcrun", "swiftc", "ffmpeg", "rsync", "systemctl", "apt", "apt-get", "gh", "terraform", "aws", "gcloud",
    ]
    private static let commonCommands: Set<String> = [
        "cd", "ls", "rm", "cp", "mv", "cat", "make", "open", "go", "swift", "python", "python3", "node", "ruby", "tar", "find", "grep", "echo",
        "export", "source", "defaults", "kill", "touch", "tail", "head", "code",
    ]

    // MARK: Lines

    private static func weight(of line: String) -> Int {
        var weight = 0
        if statements.contains(where: line.hasPrefix), signs.contains(where: line.contains) { weight += 2 }
        if operators.contains(where: line.contains) { weight += 1 }
        if let last = line.last, "{};".contains(last) || line.hasSuffix("),") || line.hasSuffix("]") || line.hasSuffix("({") { weight += 1 }
        if line.hasPrefix("//") || line.hasPrefix("/*") || line.hasPrefix("@") && !line.contains(" ") || line.hasPrefix("}") { weight += 1 }
        if isCall(line) { weight += 1 }
        return weight
    }

    /// "name(…)", with the parenthesis right after the word, as prose never has it.
    private static func isCall(_ line: String) -> Bool {
        guard let open = line.firstIndex(of: "("), open > line.startIndex, line.contains(")") else { return false }
        let before = line[line.index(before: open)]
        return before.isLetter || before.isNumber || before == "_"
    }

    private static let statements = [
        "let ", "var ", "const ", "func ", "function ", "def ", "class ", "struct ", "enum ", "protocol ", "interface ", "type ", "import ",
        "from ", "return ", "return;", "if ", "if(", "for ", "for(", "while ", "guard ", "switch ", "case ", "public ", "private ", "static ",
        "export ", "async ", "await ", "fn ", "use ", "package ", "#include", "#import", "@", "try ", "else", "} else", "extension ", "void ", "int ",
    ]
    private static let signs = ["=", "(", "{", ";", "\"", "'", "<", "::", ": "]
    private static let operators = ["=>", "->", "==", "!=", "&&", "||", "::", "()", ":=", "+=", " = ", "?.", "</"]

    /// The first one with something only it has.
    private static func language(of text: String) -> String? {
        let marks: [(String, [String])] = [
            ("go", [":= ", "func (", "package main", "fmt."]),
            ("rust", ["fn ", "let mut ", "println!", "impl "]),
            ("swift", ["func ", "guard ", "let ", "@State", "import SwiftUI", "import Foundation", ": some View", "extension ", "nil"]),
            ("ts", ["const ", "=> ", "function ", "===", "console.", "export ", "interface "]),
            ("python", ["def ", "elif ", "self.", "import ", "print(", "None"]),
            ("cpp", ["#include", "#import", "std::", "void ", "int ", "public ", "private "]),
            ("css", ["px;", "color:", "display:", "margin", "padding:"]),
        ]
        return marks.first { $0.1.contains(where: text.contains) }?.0
    }

    private static func isEditor(_ bundleID: String) -> Bool {
        let id = bundleID.lowercased()
        return ["com.apple.dt.xcode", "com.apple.terminal", "com.microsoft.vscode", "com.todesktop.230313mzl4w4u92", "dev.zed.zed", "com.googlecode.iterm2"]
            .contains(id) || ["com.jetbrains.", "com.sublimetext.", "com.mitchellh.ghostty", "dev.warp."].contains(where: id.hasPrefix)
    }
}
