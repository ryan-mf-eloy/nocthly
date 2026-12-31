import Foundation

/// A command as people paste it, taken apart the way a shell would. Nothing is expanded: no variables, no pipes.
nonisolated struct ShellWords: Equatable {
    struct Variable: Equatable {
        var name: String
        var value: String
    }

    /// `NAME=value` in front of the command.
    var variables: [Variable] = []
    var command: String
    var arguments: [String]

    init(command: String, arguments: [String], variables: [Variable] = []) {
        (self.command, self.arguments, self.variables) = (command, arguments, variables)
    }

    /// `nil` when there is no command or a quote never ends.
    init?(_ line: String) {
        guard var words = Self.split(line) else { return nil }
        while let first = words.first, let equals = first.firstIndex(of: "="), Self.isVariableName(first[..<equals]) {
            variables.append(Variable(name: String(first[..<equals]), value: String(first[first.index(after: equals)...])))
            words.removeFirst()
        }
        guard let command = words.first, !command.isEmpty else { return nil }
        self.command = command
        arguments = Array(words.dropFirst())
    }

    static func split(_ line: String) -> [String]? {
        var words: [String] = []
        var word: String?
        var quote: Character?
        var isEscaped = false
        for character in line {
            if isEscaped, character.isNewline {
                // The command goes on in the next line, as in most instructions.
                isEscaped = false
            } else if isEscaped {
                // Inside double quotes the backslash only escapes what matters there.
                if quote == "\"", character != "\"", character != "\\" { word = (word ?? "") + "\\" }
                word = (word ?? "") + String(character)
                isEscaped = false
            } else if character == "\\", quote != "'" {
                isEscaped = true
            } else if let open = quote {
                if character == open { quote = nil } else { word = (word ?? "") + String(character) }
            } else if character == "'" || character == "\"" {
                quote = character
                word = word ?? ""
            } else if character.isWhitespace {
                if let done = word { words.append(done) }
                word = nil
            } else {
                word = (word ?? "") + String(character)
            }
        }
        guard quote == nil, !isEscaped else { return nil }
        if let done = word { words.append(done) }
        return words
    }

    static func isVariableName(_ text: some StringProtocol) -> Bool {
        guard let first = text.first, first == "_" || (first.isASCII && first.isLetter) else { return false }
        return text.allSatisfy { $0 == "_" || ($0.isASCII && ($0.isLetter || $0.isNumber)) }
    }
}

/// Text from outside, made safe to judge by eye: characters that hide or reorder what is around them are spelled out.
nonisolated func revealed(_ text: String) -> String {
    text.unicodeScalars.reduce(into: "") { result, scalar in
        switch scalar.properties.generalCategory {
        case .control, .format, .privateUse, .surrogate, .unassigned, .lineSeparator, .paragraphSeparator:
            result += "\\u{" + String(scalar.value, radix: 16, uppercase: true) + "}"
        default:
            result.unicodeScalars.append(scalar)
        }
    }
}
