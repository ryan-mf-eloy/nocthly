import Foundation
import NocthlyCore

/// A secret in the middle of something longer, given away by what is written before it: "senha: …", a line of an .env
/// file, the header of a request, an address with the password in it.
enum LabelledSecret {
    static func reason(in bytes: [UInt8]) -> ClipRefusal.Reason? {
        let lowercased = bytes.map { $0.isUpper ? $0 + 0x20 : $0 }
        for label in labels {
            var start = 0
            while let found = lowercased.firstRange(of: label.name, from: start) {
                start = found.upperBound
                guard let value = value(after: found, in: bytes, label) else { continue }
                if label.isForPeople ? isPassword(value) : isKey(value) { return label.isForPeople ? .looksLikePassword : .token }
            }
        }
        if hasPasswordInAddress(bytes) || hasLoginOfCommand(bytes, lowercased) { return .looksLikePassword }
        return nil
    }

    private struct Label: Sendable {
        let name: StaticString
        /// Written by people, who choose passwords with words in them and put words around them. The others are written by
        /// programs, and in code the same place often has the name of something.
        var isForPeople = false
    }

    private static let labels: [Label] = [
        Label(name: "senha", isForPeople: true), Label(name: "password", isForPeople: true), Label(name: "passwd", isForPeople: true),
        Label(name: "passphrase", isForPeople: true), Label(name: "passwort", isForPeople: true), Label(name: "contrase\u{f1}a", isForPeople: true),
        Label(name: "secret"), Label(name: "token"), Label(name: "api_key"), Label(name: "api-key"), Label(name: "apikey"),
        Label(name: "api key"), Label(name: "access_key"), Label(name: "access-key"), Label(name: "accesskey"), Label(name: "accountkey"),
        Label(name: "private_key"), Label(name: "private-key"), Label(name: "privatekey"), Label(name: "secret_key"),
        Label(name: "secret-key"), Label(name: "secretkey"), Label(name: "secret_key_base"),
        Label(name: "bearer "), Label(name: "authorization: basic "),
    ]

    // MARK: What is after the label

    /// The word after "senha:", `"password": "`, "TOKEN=", "senha do wifi é" and the like.
    private static func value(after label: Range<Int>, in bytes: [UInt8], _ kind: Label) -> Substring? {
        let line = String(decoding: bytes[label.upperBound...].prefix(240).prefix { $0 != 0x0A && $0 != 0x0D }, as: UTF8.self)
        var rest = line[...]
        if bytes[label.upperBound - 1] != 0x20 {
            // "Bearer" has its value right after. The others need a sign between the two.
            rest = rest.drop { "\"'`]*".contains($0) }
            if kind.isForPeople { rest = rest.droppingConnectors() }
            guard let after = rest.droppingSeparator() else { return nil }
            rest = after
        }
        rest = rest.drop { "\"'`* \t".contains($0) }
        let value = rest.prefix { !$0.isWhitespace && !"\"'`".contains($0) }.trimmingEnd { ",;)".contains($0) }
        return value.isEmpty ? nil : value
    }

    private static func isPassword(_ value: Substring) -> Bool {
        guard value.count >= 6, isLiteral(value) else { return false }
        let bytes = value.utf8, hasLetter = bytes.contains(where: \.isLetter), hasDigit = bytes.contains(where: \.isDigit)
        if hasLetter { return hasDigit || bytes.dropLast().contains { "@#$%&!".utf8.contains($0) } }
        return bytes.count >= 8 && bytes.allSatisfy(\.isDigit)
    }

    private static func isKey(_ value: Substring) -> Bool {
        guard value.utf8.count >= 12, isLiteral(value), value.utf8.contains(where: \.isLetter), value.utf8.contains(where: \.isDigit) else {
            return false
        }
        return WordShape(value).averageRun < 3.4
    }

    /// Something written out, and not the name of what has it, an example or a date.
    private static func isLiteral(_ value: Substring) -> Bool {
        guard let first = value.first, !"$<{[(%/~.\\&".contains(first), !value.contains(where: { "(<>{}[…".contains($0) }),
              !value.contains("://"), !value.contains("***"), !PasswordWord.isAccount(value), value.utf8.count <= 512
        else { return false }
        let lowercased = value.lowercased()
        guard !["xxxx", "example", "exemplo", "your", "placeholder", "changeme", "process.env", "0000"].contains(where: lowercased.contains) else {
            return false
        }
        // config.token2, response.data.password
        let names = value.split(separator: ".", omittingEmptySubsequences: false)
        let isChain = names.count > 1 && names.allSatisfy { ($0.first?.isLetter ?? false) && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" } }
        return !isChain || value.utf8.count > 40
    }

    // MARK: Addresses and commands

    /// postgres://user:password@host
    private static func hasPasswordInAddress(_ bytes: [UInt8]) -> Bool {
        var start = 0
        while let mark = bytes.firstRange(of: "://", from: start) {
            start = mark.upperBound
            let authority = bytes[start...].prefix { !$0.isBlank && !"/?#\"'<>".utf8.contains($0) }
            guard let at = authority.lastIndex(of: UInt8(ascii: "@")),
                  let colon = authority[..<at].firstIndex(of: UInt8(ascii: ":")), colon + 1 < at
            else { continue }
            let password = String(decoding: authority[(colon + 1)..<at], as: UTF8.self)
            if password.count >= 4, !"$<{[*".contains(password.prefix(1)), !["password", "senha", "pass", "secret"].contains(password.lowercased()) {
                return true
            }
        }
        return false
    }

    /// curl -u user:password
    private static func hasLoginOfCommand(_ bytes: [UInt8], _ lowercased: [UInt8]) -> Bool {
        guard lowercased.firstRange(of: "curl ") != nil else { return false }
        return ([" -u ", " --user "] as [StaticString]).contains { option in
            guard let found = bytes.firstRange(of: option) else { return false }
            let login = bytes[found.upperBound...].prefix { !$0.isBlank }.filter { !"\"'".utf8.contains($0) }
            guard let colon = login.firstIndex(of: UInt8(ascii: ":")) else { return false }
            let password = login[(colon + 1)...]
            return password.count >= 4 && password.first != UInt8(ascii: "$") && password.first != UInt8(ascii: "<")
        }
    }
}

private extension Substring {
    /// "do wifi", "da Netflix", "for the guests": what a password is of, up to three words.
    func droppingConnectors() -> Substring {
        let connectors: Set<Substring> = ["do", "da", "de", "dos", "das", "for", "of", "to", "para", "no", "na", "wifi", "wi-fi"]
        var rest = self
        for turn in 0..<4 {
            let trimmed = rest.drop { $0 == " " }
            let word = trimmed.prefix { $0.isLetter || $0 == "-" }
            guard !word.isEmpty, trimmed.startIndex != rest.startIndex, !Self.verbs.contains(word.lowercased()),
                  turn > 0 || connectors.contains(Substring(word.lowercased()))
            else { return rest }
            rest = trimmed[word.endIndex...]
        }
        return rest
    }

    /// `nil` when nothing ties the label to what comes after it.
    func droppingSeparator() -> Substring? {
        let rest = drop { $0 == " " || $0 == "\t" }
        for sign in [":=", "=>", ":", "="] where rest.hasPrefix(sign) { return rest.dropFirst(sign.count) }
        let word = rest.prefix { $0.isLetter }
        return rest.startIndex != startIndex && Self.verbs.contains(word.lowercased()) ? rest.dropFirst(word.count) : nil
    }

    static var verbs: Set<String> { ["\u{e9}", "is", "eh", "ist", "es"] }

    func trimmingEnd(while isUnwanted: (Character) -> Bool) -> Substring {
        var rest = self
        while let last = rest.last, isUnwanted(last) { rest.removeLast() }
        return rest
    }
}
