import Foundation
import NocthlyCore

/// A secret in the middle of something longer, given away by what is written before it: "senha: …", a line of an .env
/// file, the header of a request, an address with the password in it.
enum LabelledSecret {
    static func reason(in bytes: [UInt8]) -> ClipRefusal.Reason? {
        let lowercased = bytes.map { $0.isUpper ? $0 + 0x20 : $0 }
        for label in labels {
            for found in lowercased.places(of: label.name) {
                let near = bytes[found.upperBound...].prefix(reach)
                guard label.kind.isAllowed(at: found, in: bytes), label.kind.canFollow(near, isShort: bytes.count <= noteLength) else { continue }
                let value = value(after: found, in: bytes, label.kind)
                switch label.kind {
                case .people, .short:
                    let said = value.flatMap { value in
                        isPassword(value) || isFourDigits(value) && SentPassword.isOfSomebody(found, in: bytes)
                            || bytes.count <= noteLength && (label.kind == .people || SentPassword.isAfterLogin(found.lowerBound, in: bytes, needsSign: true))
                            && SentPassword.isChosenWord(value, after: found, in: bytes) ? value : nil
                    }
                    if let password = said ?? SentPassword.value(after: found, in: bytes), password.count > 11 || !isOfMeeting(found, in: lowercased) {
                        return .looksLikePassword
                    }
                case .loose:
                    let password = value.flatMap(SentPassword.madeUp) ?? SentPassword.value(after: found, in: bytes)
                    if let password, !password.allSatisfy(\.isNumber) { return .looksLikePassword }
                case .program: if let value, isKey(value) { return .token }
                case .variable: if let value, isKeyOfEnvironment(value) { return .token }
                case .anything: if let value, PasswordWord.looksRight(String(value)), isLiteral(value) { return .token }
                }
            }
        }
        if SentPassword.isPresent(in: bytes, lowercased) || hasPasswordInAddress(bytes) || hasPasswordInCommand(bytes) { return .looksLikePassword }
        return nil
    }

    /// How much of what follows a label is looked at.
    private static let reach = 240
    /// A message and not a document, in which a password can be a word like any other.
    private static let noteLength = 400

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
        /// Also the name of codes that anybody may see, as "clave" in Mexico, so what comes after has to look made up.
        case loose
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
            case .loose: return !before.isAlphanumeric && !bytes[..<range.lowerBound].suffix(7).elementsEqual("alabra ".utf8)
            case .short, .anything:
                guard !before.isAlphanumeric, !"?&".utf8.contains(before) else { return false }
                // "PASS: TestParseV2" and "KEY: value" are of programs, "PW:" is of people.
                // DB_PASS is neither.
                if bytes[range].allSatisfy(\.isUpper), after != UInt8(ascii: "="), before != UInt8(ascii: "_"), !bytes[range].starts(with: "PW".utf8) {
                    return self == .short && SentPassword.isAfterLogin(range.lowerBound, in: bytes, needsSign: true)
                }
                return self == .anything || !isTicket(bytes[..<range.lowerBound])
            case .variable: return "=:".utf8.contains(after) && bytes[range].allSatisfy { !$0.isLower }
            }
        }

        /// Whether a secret of this kind can be in what comes next, by the characters alone. Most labels have none of them near.
        func canFollow(_ near: ArraySlice<UInt8>, isShort: Bool) -> Bool {
            switch self {
            case .people, .short: isShort || near.contains { $0.isDigit || "@#$%&!".utf8.contains($0) }
            case .loose, .program, .variable: near.contains(where: \.isDigit)
            case .anything: near.contains { $0.isDigit || "@$!".utf8.contains($0) } || near.contains(where: \.isUpper) && near.contains(where: \.isLower)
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
        Label(name: "passcode", kind: .people), Label(name: "mot de passe", kind: .people), Label(name: "kennwort", kind: .people),
        Label(name: "wachtwoord", kind: .people), Label(name: "zugangscode", kind: .people), Label(name: "code d'acc\u{e8}s", kind: .people),
        Label(name: "codice di accesso", kind: .people), Label(name: "digo de acesso", kind: .people), Label(name: "digo de acceso", kind: .people),
        Label(name: "frase secreta", kind: .people), Label(name: "requirepass ", kind: .people), Label(name: "masterauth ", kind: .people),
        Label(name: "clave", kind: .loose), Label(name: "mdp", kind: .short),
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
        guard isWhole || label.upperBound < bytes.count && (" \t\"'`]*:=>|\u{2019}".utf8.contains(bytes[label.upperBound])
            || bytes[label.upperBound...].starts(with: "</key>".utf8)) else { return nil }
        let near = bytes[label.upperBound...].prefix(reach), end = near.firstIndex { $0 == 0x0A || $0 == 0x0D } ?? near.endIndex
        let line = String(decoding: near[..<end], as: UTF8.self)
        var rest = line[...]
        let isOption = bytes[..<label.lowerBound].suffix(2).elementsEqual("--".utf8) && rest.first == " "
        if let value = valueInMarkup(near, label, in: bytes) ?? valueInCall(line, label, in: bytes) { return value }
        // "Bearer" and the options of a command have their value right after. The others need a sign between the two.
        if !isWhole, !isOption {
            // <password>…</password>
            if rest.first == ">" {
                let inside = rest.dropFirst().prefix { $0 != "<" }
                return rest[inside.endIndex...].hasPrefix("</") && !inside.isEmpty && !inside.contains(where: \.isWhitespace) ? inside : nil
            }
            // "password's gato2024"
            for ending in ["'s ", "\u{2019}s "] where rest.hasPrefix(ending) {
                return SentPassword.madeUp(rest.dropFirst(ending.count).prefix { !$0.isWhitespace })
            }
            rest = rest.drop { "\"'`]*".contains($0) }
            if kind != .variable { rest = rest.droppingConnectors().droppingAside() }
            guard let after = rest.droppingSeparator() else { return kind == .people || kind == .program ? rest.nextCell() : nil }
            // Below the label, where pages and messages put it, alone in its line. YAML has a sign for it.
            if after.allSatisfy({ $0 == " " || $0 == "*" }) || ["|", "|-", "|+", ">", ">-", ">+"].contains(after.drop { $0 == " " }),
               line[..<after.startIndex].last != "=" {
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

    /// What has its value in a tag or in the next one: `<input type="password" value="…">`, `<key>Password</key><string>…`,
    /// `<entry key="password">…</entry>`.
    private static func valueInMarkup(_ near: ArraySlice<UInt8>, _ label: Range<Int>, in bytes: [UInt8]) -> Substring? {
        guard let first = near.first, first == UInt8(ascii: "<") || "\"'".utf8.contains(first) && near.dropFirst().first.map({ " >".utf8.contains($0) }) == true
        else { return nil }
        // Every form of the web has one of these, and it opens nothing.
        let name = String(decoding: bytes[max(label.lowerBound - 16, 0)..<label.lowerBound], as: UTF8.self).lowercased()
        guard !["csrf", "xsrf", "authenticity", "verification"].contains(where: name.contains) else { return nil }
        let text = String(decoding: near, as: UTF8.self)
        var rest = text[...]
        if rest.hasPrefix("</key>") {
            rest = rest.dropFirst(6).drop(while: \.isWhitespace)
            guard rest.hasPrefix("<string>") else { return nil }
            rest = rest.dropFirst(8)
        } else {
            guard let quote = rest.first, quote == "\"" || quote == "'" else { return nil }
            rest = rest.dropFirst()
            if rest.first == ">" {
                rest = rest.dropFirst()
            } else {
                let tag = rest.prefix { $0 != ">" && $0 != "<" }
                guard tag.first == " ", let start = tag.range(of: " value=\(quote)") else { return nil }
                let value = tag[start.upperBound...].prefix { $0 != quote }
                return value.isEmpty || value.contains(where: \.isWhitespace) ? nil : value
            }
        }
        let value = rest.prefix { $0 != "<" }
        return rest[value.endIndex...].hasPrefix("</") && !value.isEmpty && !value.contains(where: \.isWhitespace) ? value : nil
    }

    /// `define('DB_PASSWORD', 'gato2024')`. A list of names looks the same, so what is called has to give one a value.
    private static func valueInCall(_ line: String, _ label: Range<Int>, in bytes: [UInt8]) -> Substring? {
        guard let quote = line.first, quote == "\"" || quote == "'" else { return nil }
        let after = line.dropFirst().drop { $0 == " " }
        guard after.first == "," else { return nil }
        let name = String(decoding: bytes[max(label.lowerBound - 60, 0)..<label.lowerBound], as: UTF8.self)
        guard let open = name.lastIndex(of: "("), name[name.index(after: open)...].allSatisfy({ $0.isLetter || $0.isNumber || " \"'_.-".contains($0) }),
              ["define", "setProperty"].contains(where: name[..<open].hasSuffix)
        else { return nil }
        let written = after.dropFirst().drop { $0 == " " }
        guard let start = written.first, start == "\"" || start == "'" else { return nil }
        return written.dropFirst().prefix { $0 != start }
    }

    static func isPassword(_ value: Substring) -> Bool {
        guard value.count >= 6, isLiteral(value), !isTurn(value), !isAlgorithm(value) else { return false }
        let bytes = value.utf8, hasLetter = bytes.contains(where: \.isLetter), hasDigit = bytes.contains(where: \.isDigit)
        if hasLetter { return hasDigit || bytes.dropLast().contains { "@#$%&!".utf8.contains($0) } }
        return bytes.allSatisfy(\.isDigit)
    }

    /// "P00456", of somebody who waits to be called.
    private static func isTurn(_ value: Substring) -> Bool {
        let digits = value.utf8.dropFirst()
        return value.utf8.first?.isUpper == true && (3...5).contains(digits.count) && digits.allSatisfy(\.isDigit)
    }

    /// "password => hash256"
    private static func isAlgorithm(_ value: Substring) -> Bool {
        let name = value.prefix(while: \.isLetter)
        return ["sha", "hash", "aes", "rsa", "argon", "bcrypt", "scrypt", "string"].contains(name.lowercased())
            && value[name.endIndex...].utf8.allSatisfy { $0.isDigit || $0 == UInt8(ascii: "-") }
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
        /// What is between the user and the password after the option, when both are there.
        var userEnd: Character?
    }

    private static let commands: [Command] = [
        Command(name: "curl", option: " -u ", userEnd: ":"), Command(name: "curl", option: " --user ", userEnd: ":"),
        Command(name: "curl", option: " -u", userEnd: ":"),
        Command(name: "sshpass", option: " -p "), Command(name: "sshpass", option: " -p"), Command(name: "docker login", option: " -p "),
        // With a space after it, it asks for the password.
        Command(name: "mysql", option: " -p"), Command(name: "mariadb", option: " -p"), Command(name: "7z", option: " -p"),
        Command(name: "redis-cli", option: " -a "), Command(name: "mongosh", option: " -p "), Command(name: "zip", option: " -P "),
        Command(name: "ldapsearch", option: " -w "), Command(name: "smbclient", option: " -U ", userEnd: "%"), Command(name: "az login", option: " -p "),
        Command(name: "openssl", option: " pass:"), Command(name: "openssl", option: " -k "),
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
                    if let end = command.userEnd?.asciiValue { value = value.drop { $0 != end }.dropFirst() }
                    if isWritten(value) { return true }
                }
            }
            return false
        } || hasPasswordInPipe(bytes) || hasPasswordInFileOfWeb(bytes)
    }

    /// echo 'password' | sudo -S
    private static func hasPasswordInPipe(_ bytes: [UInt8]) -> Bool {
        ([("sudo -S", false), ("--password-stdin", false), ("chpasswd", true)] as [(StaticString, Bool)]).contains { reader, hasUser in
            var start = 0
            while let found = bytes.firstRange(of: reader, from: start) {
                let before = bytes[start..<found.lowerBound], line = Array(before[(before.lastIndex(of: 0x0A) ?? start)...])
                start = found.upperBound
                guard let echo = line.firstRange(of: "echo ") ?? line.firstRange(of: "printf "), let pipe = line.lastIndex(of: UInt8(ascii: "|")),
                      echo.upperBound < pipe
                else { continue }
                var value = line[echo.upperBound..<pipe]
                if value.starts(with: "-n ".utf8) { value = value.dropFirst(3) }
                if hasUser { value = value.drop { $0 != UInt8(ascii: ":") }.dropFirst() }
                if isWritten(value) { return true }
            }
            return false
        }
    }

    /// htpasswd -cb .htpasswd ana gato2024
    private static func hasPasswordInFileOfWeb(_ bytes: [UInt8]) -> Bool {
        for name in bytes.places(of: "htpasswd ") {
            let words = bytes[name.upperBound..<endOfCommand(from: name.upperBound, in: bytes)].split(whereSeparator: \.isBlank)
            let options = words.prefix { $0.first == UInt8(ascii: "-") }.joined(), rest = words.drop { $0.first == UInt8(ascii: "-") }
            guard options.contains(UInt8(ascii: "b")) else { continue }
            // The file is there unless the answer goes to the screen.
            let place = options.contains(UInt8(ascii: "n")) ? 1 : 2
            if rest.count > place, isWritten(rest[rest.startIndex + place]) { return true }
        }
        return false
    }

    /// The end of the line, or of the last one when a backslash joins them.
    private static func endOfCommand(from start: Int, in bytes: [UInt8]) -> Int {
        bytes[start...].indices.first { bytes[$0] == 0x0A && bytes[$0 - 1] != UInt8(ascii: "\\") } ?? bytes.count
    }

    private static let examples: Set<String> = ["password", "senha", "pass", "secret", "passwd", "mypassword", "yourpassword", "your-password", "your_password"]

    /// The password itself, and not the variable that has it or the word that stands for it in a manual.
    private static func isWritten(_ password: ArraySlice<UInt8>) -> Bool {
        // "-p3306:3306" are the ports of a container.
        guard !password.contains(UInt8(ascii: ":")) || !password.allSatisfy({ $0.isDigit || $0 == UInt8(ascii: ":") }) else { return false }
        let password = String(decoding: password, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
        return password.count >= 4 && !"$<{[*".contains(password.prefix(1)) && !examples.contains(password.lowercased())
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
        "padr\u{e3}o", "provis\u{f3}ria", "tempor\u{e1}ria", "app", "banco", "cofre", "conta", "celular", "alarme", "cart\u{e3}o", "e-mail", "email",
        "roteador", "router", "modem", "internet", "site", "portal", "del", "du", "des", "della", "di", "per", "pour", "f\u{fc}r", "vom", "wlan",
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

    private static let verbs: Set<String> = ["\u{e9}", "is", "eh", "ist", "es", "est", "\u{e8}", "lautet"]
}

extension Substring {
    func trimmingEnd(while isUnwanted: (Character) -> Bool) -> Substring {
        var rest = self
        while let last = rest.last, isUnwanted(last) { rest.removeLast() }
        return rest
    }
}
