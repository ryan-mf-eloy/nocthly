import Foundation

/// Finds code that would open something outside the windows of `StealthWindowFactory`.
struct SourceScanner {
    struct Rule {
        let name: String
        let pattern: String
        /// Allowed in StealthWindowFactory.swift.
        var isForFactory = false
    }

    static let rules: [Rule] = [
        Rule(name: "creates a window", pattern: #"\bNS(Window|Panel)\s*\(|\.init\s*\(\s*contentRect:"#, isForFactory: true),
        Rule(name: "subclasses a window", pattern: #"\bclass\s+\w+[^{]*:[^{]*\bNS(Window|Panel)\b[^{]*\{"#, isForFactory: true),
        Rule(name: "SwiftUI window scene", pattern: #"\b(WindowGroup|MenuBarExtra)\b"#),
        Rule(name: "system menu", pattern: #"(?<![\w.])Menu\s*[({]|\bNSMenu\s*\(|\.contextMenu\s*[({]|\.pickerStyle\(\s*\.menu"#),
        Rule(name: "system popover, alert or sheet", pattern: #"\.(popover|alert|sheet|confirmationDialog)\s*[({]|\bNS(Alert|Popover)\s*\("#),
        Rule(name: "system tooltip", pattern: #"\.help\s*\(|\.toolTip\s*="#),
        Rule(name: "system colour panel", pattern: #"\bColorPicker\s*\(|\bNSColorPanel\b"#),
        Rule(name: "system notification", pattern: #"\bUNUserNotification"#),
    ]

    /// - Returns: "file:line rule" for each problem.
    static func problems(in source: String, file: String, isFactory: Bool = false) -> [String] {
        let code = withoutCommentsAndStrings(source)
        return rules.filter { !(isFactory && $0.isForFactory) }.flatMap { rule -> [String] in
            guard let regex = try? NSRegularExpression(pattern: rule.pattern) else { return ["invalid rule: \(rule.name)"] }
            return regex.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap { match in
                guard let range = Range(match.range, in: code) else { return nil }
                let line = code[..<range.lowerBound].count { $0 == "\n" } + 1
                return "\(file):\(line) \(rule.name)"
            }
        }
    }

    /// Blanks comments and the text of literals, keeping every line break so that line numbers hold.
    static func withoutCommentsAndStrings(_ source: String) -> String {
        enum State { case code, lineComment, blockComment(Int), string, longString }
        let text = Array(source)
        var output: [Character] = []
        output.reserveCapacity(text.count)
        var state = State.code
        var index = 0

        func starts(_ token: String) -> Bool {
            let token = Array(token)
            return index + token.count <= text.count && Array(text[index..<index + token.count]) == token
        }
        var nextIsOnThisLine: Bool { index + 1 < text.count && !text[index + 1].isNewline }

        while index < text.count {
            let character = text[index]
            if character.isNewline {
                output.append("\n")
                index += 1
                // A stray quote, as in a regex literal, does no harm past its own line.
                switch state {
                case .lineComment, .string: state = .code
                default: break
                }
                continue
            }
            var consumed = 1
            switch state {
            case .code:
                if starts("//") {
                    state = .lineComment
                } else if starts("/*") {
                    (state, consumed) = (.blockComment(1), 2)
                } else if starts("\"\"\"") {
                    (state, consumed) = (.longString, 3)
                } else if character == "\"" {
                    state = .string
                } else {
                    output.append(character)
                }
            case .lineComment:
                break
            case .blockComment(let depth):
                if starts("*/") {
                    (state, consumed) = (depth == 1 ? .code : .blockComment(depth - 1), 2)
                } else if starts("/*") {
                    (state, consumed) = (.blockComment(depth + 1), 2)
                }
            case .string:
                if character == "\\" { consumed = nextIsOnThisLine ? 2 : 1 } else if character == "\"" { state = .code }
            case .longString:
                if character == "\\" {
                    consumed = nextIsOnThisLine ? 2 : 1
                } else if starts("\"\"\"") {
                    (state, consumed) = (.code, 3)
                }
            }
            index += consumed
        }
        return String(output)
    }
}
