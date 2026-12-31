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
                guard label.kind.isAllowed(at: found, in: bytes) else { continue }
                let value = value(after: found, in: bytes, label.kind)
                switch label.kind {
                case .people, .short:
                    let said = value.flatMap { isPassword($0) || isFourDigits($0) && SentPassword.isOfSomebody(found, in: bytes) ? $0 : nil }
                    if let password = said ?? SentPassword.value(after: found, in: bytes), password.count > 11 || !isOfMeeting(found, in: lowercased) {
                        return .looksLikePassword
                    }
                case .program: if let value, isKey(value) { return .token }
                case .variable: if let value, isKeyOfEnvironment(value) { return .token }
                case .anything: if let value, PasswordWord.looksRight(String(value)), isLiteral(value) { return .token }
                }
            }
        }
        if SentPassword.isPresent(in: bytes, lowercased) || hasPasswordInAddress(bytes) || hasPasswordInCommand(bytes) { return .looksLikePassword }
        return nil
    }

    /// What opens a meeting is sent to everybody who comes, a few lines from its address.
    private static func isOfMeeting(_ label: Range<Int>, in bytes: [UInt8]) -> Bool {
        let around = Array(bytes[max(label.lowerBound - 500, 0)..<min(label.upperBound + 500, bytes.count)])
        return meetings.contains { around.firstRange(of: $0) != nil }
    }

    private static let meetings: [StaticString] = [
        "zoom.us/", "teams.microsoft.com/", "teams.live.com/", "meet.google.com/", "webex.com/", "id da reuni", "meeting id",
    ]

    private enum Kind {
        /// Written by people, who choose passwords with words in them and put words around them.
        case people
        /// The same, when it is not the end of another word nor the result of a test.
        case short
        /// Written by programs. In code the same place often has the name of something.
        case program
        /// The end of the name of a variable of the environment, as in ENCRYPTION_KEY=….
        case variable
        /// Also the name of a thousand other things, so what comes after has to look like a secret by itself.
        case anything

        func isAllowed(at range: Range<Int>, in bytes: [UInt8]) -> Bool {
            let before = range.lowerBound > 0 ? bytes[range.lowerBound - 1] : 0x20
            let after = range.upperBound < bytes.count ? bytes[range.upperBound] : 0x20
            switch self {
            case .people, .program: return true
            case .short, .anything:
                guard !before.isAlphanumeric, !"?&".utf8.contains(before) else { return false }
                // "PASS: TestParseV2" and "KEY: value" are of programs, "PW:" is of people.
                if bytes[range].allSatisfy(\.isUpper), after != UInt8(ascii: "="), !bytes[range].starts(with: "PW".utf8) {
                    return self == .short && SentPassword.isAfterLogin(range.lowerBound, in: bytes, needsSign: true)
                }
                return self == .anything || !isTicket(bytes[..<range.lowerBound])
            case .variable: return "=:".utf8.contains(after) && bytes[range].allSatisfy { !$0.isLower }
            }
        }

        /// "Boarding pass: LA8084", "First pass: 1024x768", "Low pass: 12000Hz"
        private func isTicket(_ before: ArraySlice<UInt8>) -> Bool {
            let words = String(decoding: before.suffix(9), as: UTF8.self).lowercased()
            return ["boarding ", "season ", "day ", "low ", "high ", "first ", "second ", "1st ", "2nd "].contains(where: words.hasSuffix)
        }
    }

    private struct Label: Sendable {
        let name: StaticString
        var kind = Kind.program
    }

    private static let labels: [Label] = [
        Label(name: "senha", kind: .people), Label(name: "password", kind: .people), Label(name: "passwd", kind: .people),
        Label(name: "passphrase", kind: .people), Label(name: "passwort", kind: .people), Label(name: "contrase\u{f1}a", kind: .people),
        Label(name: "passcode", kind: .people),
        Label(name: "pass", kind: .short), Label(name: "pwd", kind: .short), Label(name: "psk", kind: .short), Label(name: "pw", kind: .short),
        Label(name: "_key", kind: .variable), Label(name: "key", kind: .anything), Label(name: "chave", kind: .anything),
        Label(name: "secret"), Label(name: "token"), Label(name: "api_key"), Label(name: "api-key"), Label(name: "apikey"),
        Label(name: "api key"), Label(name: "access_key"), Label(name: "access-key"), Label(name: "accesskey"), Label(name: "accountkey"),
        Label(name: "private_key"), Label(name: "private-key"), Label(name: "privatekey"), Label(name: "secret_key"),
        Label(name: "secret-key"), Label(name: "secretkey"), Label(name: "secret_key_base"), Label(name: "presharedkey"),
        Label(name: "access key"), Label(name: "private key"), Label(name: "secret key"), Label(name: "chave privada"), Label(name: "chave secreta"),
        Label(name: "bearer "), Label(name: "authorization: basic "), Label(name: "authtoken "),
    ]

    // MARK: What is after the label

    /// The word after "senha:", `"password": "`, "TOKEN=", "senha do wifi é", "--password" and the like.
    private static func value(after label: Range<Int>, in bytes: [UInt8], _ kind: Kind) -> Substring? {
        let isWhole = bytes[label.upperBound - 1] == 0x20
        // "tokens", "keyboard": most of what is found is the beginning of another word.
        guard isWhole || label.upperBound < bytes.count && " \t\"'`]*:=>|".utf8.contains(bytes[label.upperBound]) else { return nil }
        let near = bytes[label.upperBound...].prefix(240), end = near.firstIndex { $0 == 0x0A || $0 == 0x0D } ?? near.endIndex
        let line = String(decoding: near[..<end], as: UTF8.self)
        var rest = line[...]
        let isOption = bytes[..<label.lowerBound].suffix(2).elementsEqual("--".utf8) && rest.first == " "
        // "Bearer" and the options of a command have their value right after. The others need a sign between the two.
        if !isWhole, !isOption {
            // <password>…</password>
            if rest.first == ">" {
                let inside = rest.dropFirst().prefix { $0 != "<" }
                return rest[inside.endIndex...].hasPrefix("</") && !inside.isEmpty && !inside.contains(where: \.isWhitespace) ? inside : nil
            }
            rest = rest.drop { "\"'`]*".contains($0) }
            if kind != .variable { rest = rest.droppingConnectors().droppingAside() }
            guard let after = rest.droppingSeparator() else { return kind == .people || kind == .program ? rest.nextCell() : nil }
            // Below the label, where pages and messages put it, alone in its line.
            if after.allSatisfy({ $0 == " " || $0 == "*" }), line[..<after.startIndex].last != "=" {
                let next = near[end...].drop(while: \.isBlank).prefix { $0 != 0x0A && $0 != 0x0D }
                let below = String(decoding: next, as: UTF8.self)[...].trimmingEnd(while: \.isWhitespace)
                return below.isEmpty || below.contains(where: \.isWhitespace) || below.last == ":" ? nil : below
            }
            rest = after
        }
        rest = rest.drop { "\"'`* \t".contains($0) }
        let value = rest.prefix { !$0.isWhitespace && !"\"'`".contains($0) }.trimmingEnd { ",;)".contains($0) }
        return value.isEmpty ? nil : value
    }

    static func isPassword(_ value: Substring) -> Bool {
        guard value.count >= 6, isLiteral(value) else { return false }
        let bytes = value.utf8, hasLetter = bytes.contains(where: \.isLetter), hasDigit = bytes.contains(where: \.isDigit)
        if hasLetter { return hasDigit || bytes.dropLast().contains { "@#$%&!".utf8.contains($0) } }
        return bytes.allSatisfy(\.isDigit)
    }

    static func isFourDigits(_ value: Substring) -> Bool { (4...5).contains(value.utf8.count) && value.utf8.allSatisfy(\.isDigit) }

    private static func isKeyOfEnvironment(_ value: Substring) -> Bool {
        let key = value.hasPrefix("base64:") ? value.dropFirst(7) : value
        guard key.utf8.count >= 16, key.utf8.allSatisfy({ $0.isAlphanumeric || "+/=-_".utf8.contains($0) }), isKey(key) else { return false }
        // CACHE_KEY=users_v2_by_city
        let shape = WordShape(key)
        return shape.hasUpper || !key.contains("_") || shape.averageRun < 2.6
    }

    private static func isKey(_ value: Substring) -> Bool {
        guard value.utf8.count >= 12, value.utf8.contains(where: \.isLetter), value.utf8.contains(where: \.isDigit), isLiteral(value) else {
            return false
        }
        return WordShape(value).averageRun < 3.4
    }

    /// Something written out, and not the name of what has it, an example or a date.
    private static func isLiteral(_ value: Substring) -> Bool {
        guard let first = value.first, !"$<{[(%/~.\\&-".contains(first), !value.contains(where: { "(<>{}[…".contains($0) }),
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
            if isWritten(authority[(colon + 1)..<at]) { return true }
        }
        return false
    }

    private struct Command: Sendable {
        let name: StaticString
        let option: StaticString
        /// What comes after the option is "user:password".
        var hasUser = false
    }

    private static let commands: [Command] = [
        Command(name: "curl", option: " -u ", hasUser: true), Command(name: "curl", option: " --user ", hasUser: true),
        Command(name: "sshpass", option: " -p "), Command(name: "sshpass", option: " -p"), Command(name: "docker login", option: " -p "),
        // With a space after it, it asks for the password.
        Command(name: "mysql", option: " -p"),
    ]

    private static func hasPasswordInCommand(_ bytes: [UInt8]) -> Bool {
        commands.contains { command in
            var start = 0
            while let name = bytes.firstRange(of: command.name, from: start) {
                // The same name again before the end is looked at with this one.
                start = endOfCommand(from: name.upperBound, in: bytes)
                let rest = Array(bytes[name.upperBound..<start])
                var index = 0
                while let option = rest.firstRange(of: command.option, from: index) {
                    index = option.upperBound
                    var value = rest[index...].prefix { !$0.isBlank }
                    if command.hasUser { value = value.drop { $0 != UInt8(ascii: ":") }.dropFirst() }
                    if isWritten(value) { return true }
                }
            }
            return false
        } || hasPasswordForSudo(bytes)
    }

    /// echo 'password' | sudo -S
    private static func hasPasswordForSudo(_ bytes: [UInt8]) -> Bool {
        var start = 0
        while let sudo = bytes.firstRange(of: "sudo -S", from: start) {
            let before = bytes[start..<sudo.lowerBound], line = Array(before[(before.lastIndex(of: 0x0A) ?? start)...])
            start = sudo.upperBound
            guard let echo = line.firstRange(of: "echo "), let pipe = line.lastIndex(of: UInt8(ascii: "|")), echo.upperBound < pipe else { continue }
            if isWritten(line[echo.upperBound..<pipe]) { return true }
        }
        return false
    }

    /// The end of the line, or of the last one when a backslash joins them.
    private static func endOfCommand(from start: Int, in bytes: [UInt8]) -> Int {
        bytes[start...].indices.first { bytes[$0] == 0x0A && bytes[$0 - 1] != UInt8(ascii: "\\") } ?? bytes.count
    }

    /// The password itself, and not the variable that has it or the word that stands for it in a manual.
    private static func isWritten(_ password: ArraySlice<UInt8>) -> Bool {
        // "-p3306:3306" are the ports of a container.
        guard !password.contains(UInt8(ascii: ":")) || !password.allSatisfy({ $0.isDigit || $0 == UInt8(ascii: ":") }) else { return false }
        let password = String(decoding: password, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
        return password.count >= 4 && !"$<{[*".contains(password.prefix(1)) && !["password", "senha", "pass", "secret"].contains(password.lowercased())
    }
}

private extension Substring {
    /// "do wifi", "da Netflix", "for ana@example.com", "5GHz": what a password is of, up to six words.
    func droppingConnectors() -> Substring {
        var rest = self
        for turn in 0..<6 {
            let trimmed = rest.drop { $0 == " " }
            let word = trimmed.prefix { !$0.isWhitespace && !":=".contains($0) }
            guard let last = word.last, last.isLetter || last.isNumber || "-+".contains(last), trimmed.startIndex != rest.startIndex,
                  word.allSatisfy({ $0.isLetter || $0.isNumber || "-+.,@_".contains($0) }), !Self.verbs.contains(word.lowercased()),
                  turn > 0 || Self.connectors.contains(word.lowercased()) || word.isBand
            else { return rest }
            rest = trimmed[word.endIndex...]
        }
        return rest
    }

    private static let connectors: Set<String> = [
        "do", "da", "de", "dos", "das", "for", "of", "to", "para", "no", "na", "wifi", "wi-fi", "nova", "atual", "inicial", "mestra", "mestre",
        "padr\u{e3}o", "provis\u{f3}ria", "tempor\u{e1}ria",
    ]

    /// "5G", "2.4GHz": a network says it, and its password too.
    private var isBand: Bool {
        let number = prefix { $0.isNumber || ".,".contains($0) }
        return (1...3).contains(number.count) && ["g", "ghz"].contains(self[number.endIndex...].lowercased())
    }

    /// " (wifi)", " [temporary]"
    func droppingAside() -> Substring {
        let rest = drop { $0 == " " }
        guard rest.startIndex != startIndex, let close = ["(": ")", "[": "]"][rest.first ?? " "] as Character?,
              let end = rest.prefix(40).firstIndex(of: close)
        else { return self }
        return rest[rest.index(after: end)...]
    }

    /// `nil` when nothing ties the label to what comes after it.
    func droppingSeparator() -> Substring? {
        let rest = drop { $0 == " " || $0 == "\t" }
        for sign in [":=", "=>", ":", "="] where rest.hasPrefix(sign) { return rest.dropFirst(sign.count) }
        let word = rest.prefix { $0.isLetter }
        guard rest.startIndex != startIndex, Self.verbs.contains(word.lowercased()) else { return nil }
        let after = rest.dropFirst(word.count), sign = after.drop { $0 == " " }
        return sign.first == ":" ? sign.dropFirst() : after
    }

    /// What is beside the label in a table, when it is one word. A short one is more often the type of a column.
    func nextCell() -> Substring? {
        let space = prefix { $0 == " " || $0 == "\t" }, rest = self[space.endIndex...]
        guard rest.first == "|" || space.contains("\t") else { return nil }
        let cell = rest.drop { "| \t".contains($0) }.prefix { $0 != "|" && $0 != "\t" }.trimmingEnd { $0 == " " }
        return cell.utf8.count >= 8 && !cell.contains(" ") ? cell : nil
    }

    private static let verbs: Set<String> = ["\u{e9}", "is", "eh", "ist", "es"]
}

extension Substring {
    func trimmingEnd(while isUnwanted: (Character) -> Bool) -> Substring {
        var rest = self
        while let last = rest.last, isUnwanted(last) { rest.removeLast() }
        return rest
    }
}
