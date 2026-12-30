import Foundation
import NocthlyCore

/// Reads the JSON a language model wrote, whatever it wrapped around it.
enum LenientJSON {
    /// The first JSON object or array in the text. Accepts code fences, prose before and after, and trailing commas.
    static func value(in text: String) -> JSONValue? {
        let characters = Array(text)
        var index = 0
        while let start = characters[index...].firstIndex(where: { $0 == "{" || $0 == "[" }) {
            if let end = closing(of: start, in: characters), let value = parse(characters[start...end]) { return value }
            index = start + 1
        }
        return nil
    }

    /// Every complete object found at any depth, for lists cut off by the output limit.
    static func objects(in text: String) -> [JSONValue] {
        let characters = Array(text)
        var found: [JSONValue] = []
        var index = 0
        while let start = characters[index...].firstIndex(of: "{") {
            if let end = closing(of: start, in: characters), let value = parse(characters[start...end]) {
                found.append(value)
                index = end + 1
            } else {
                index = start + 1
            }
        }
        return found
    }

    /// Index of the bracket that closes the one at `start`, ignoring brackets inside strings.
    private static func closing(of start: Int, in characters: [Character]) -> Int? {
        var depth = 0
        var isInString = false
        var isEscaped = false
        for index in start..<characters.count {
            let character = characters[index]
            if isInString {
                if isEscaped { isEscaped = false }
                else if character == "\\" { isEscaped = true }
                else if character == "\"" { isInString = false }
                continue
            }
            switch character {
            case "\"": isInString = true
            case "{", "[": depth += 1
            case "}", "]":
                depth -= 1
                if depth == 0 { return index }
            default: break
            }
        }
        return nil
    }

    private static func parse(_ characters: ArraySlice<Character>) -> JSONValue? {
        let text = String(characters)
        return (try? JSONValue(parsing: text)) ?? (try? JSONValue(parsing: withoutTrailingCommas(characters)))
    }

    private static func withoutTrailingCommas(_ characters: ArraySlice<Character>) -> String {
        var result: [Character] = []
        var isInString = false
        var isEscaped = false
        for character in characters {
            if isInString {
                if isEscaped { isEscaped = false }
                else if character == "\\" { isEscaped = true }
                else if character == "\"" { isInString = false }
            } else if character == "\"" {
                isInString = true
            } else if character == "}" || character == "]" {
                while let last = result.last, last.isWhitespace || last == "," { result.removeLast() }
            }
            result.append(character)
        }
        return String(result)
    }
}
