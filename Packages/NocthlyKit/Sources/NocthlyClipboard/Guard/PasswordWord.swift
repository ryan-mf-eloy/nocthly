import Foundation

/// How a word is put together: how long the stretches are of letters that read as a word, and of digits.
struct WordShape {
    private(set) var hasLower = false
    private(set) var hasUpper = false
    private(set) var hasDigit = false
    private(set) var symbols: [UInt8] = []
    private var characters = 0
    private(set) var runs = 0
    private var letters = 0
    private var vowels = 0

    private enum Kind { case none, lower, upper, capital, digit }

    /// Around 2 in what a machine made up. In `camelCase`, `snake_case`, names and codes it is 3 or more, since those have
    /// words in them.
    var averageRun: Double { runs == 0 ? 0 : Double(characters) / Double(runs) }
    /// Words of the languages with this alphabet have around 0.4. Letters by chance, half of that.
    var vowelShare: Double { letters == 0 ? 0 : Double(vowels) / Double(letters) }
    /// Lowercase, uppercase and digits.
    var isMixed: Bool { hasLower && hasUpper && hasDigit }

    init(_ word: some StringProtocol) {
        var last = Kind.none
        for byte in word.utf8 {
            var kind = Kind.none
            switch byte {
            case _ where byte.isLower:
                hasLower = true
                kind = .lower
                // One capital starts a word.
                if last == .capital { last = .lower }
            case _ where byte.isUpper:
                hasUpper = true
                if last == .capital { last = .upper }
                kind = last == .upper ? .upper : .capital
            case _ where byte.isDigit:
                hasDigit = true
                kind = .digit
            default:
                symbols.append(byte)
            }
            if kind != .none {
                characters += 1
                if kind != last { runs += 1 }
            }
            if byte.isLetter {
                letters += 1
                if "aeiouAEIOU".utf8.contains(byte) { vowels += 1 }
            }
            last = kind
        }
    }
}

/// One long mixed word that is nothing people usually copy.
enum PasswordWord {
    static func looksRight(_ text: String) -> Bool {
        // Quotes and commas around it came along from where it was written.
        let word = text.trimmingCharacters(in: around)
        guard (8...256).contains(word.utf8.count), word.utf8.allSatisfy({ $0 > 0x20 && $0 < 0x7F }) else { return false }
        if isFromApple(word) { return true }
        // What is ordinary takes the longest to find out, so it is asked last.
        let shape = WordShape(word)
        return (isFromPerson(word) || isMixed(shape, length: word.utf8.count)) && !isOrdinary(word, shape)
    }

    private static func isMixed(_ shape: WordShape, length: Int) -> Bool {
        let signs = shape.symbols.count { "!@#$%^&*?~|".utf8.contains($0) }
        let kinds = [shape.hasLower, shape.hasUpper, shape.hasDigit, signs > 0].count { $0 }
        return switch length {
        case ..<10: kinds == 4 && shape.averageRun < 2
        case ..<12: kinds >= 3 && signs > 0 && shape.averageRun < 2.5
        default:
            if kinds >= 3 { shape.averageRun < 2.5 || shape.averageRun < 3.6 && shape.vowelShare < 0.25 }
            // Only letters. Initials do this too, so the word has to be harder to read.
            else { shape.hasLower && shape.hasUpper && shape.averageRun < 2.3 && shape.vowelShare < 0.3 }
        }
    }

    private static let around = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'`,;"))

    // MARK: Passwords with a form of their own

    /// "abcdef-ghijk1-lMnopq", which macOS suggests.
    private static func isFromApple(_ word: String) -> Bool {
        let groups = word.utf8.split(separator: UInt8(ascii: "-"), omittingEmptySubsequences: false)
        guard groups.count == 3, groups.allSatisfy({ $0.count == 6 && $0.allSatisfy(\.isAlphanumeric) }) else { return false }
        let all = groups.joined()
        return all.count { $0.isLower } >= 14 && all.contains(where: \.isDigit) && all.contains(where: \.isUpper)
    }

    /// "Summer2026!", "Casa@2024", "P@ssw0rd", "senha123": what people make up, and what the lists of leaked passwords are
    /// full of.
    private static func isFromPerson(_ word: String) -> Bool {
        let bytes = Array(word.utf8)
        let name = bytes.prefix(while: \.isLetter), rest = bytes[name.endIndex...]
        // "Password1", which passes for a capital, a letter and a number. In lowercase it is the name of a field.
        if name.first?.isUpper == true, (1...2).contains(rest.count), rest.allSatisfy(\.isDigit),
           greetings.contains(String(decoding: name, as: UTF8.self).lowercased()) { return true }
        if ["senha", "mudar", "admin", "qwerty", "password", "welcome", "changeme", "trocar"].contains(String(decoding: name, as: UTF8.self).lowercased()) {
            let digits = rest.prefix(while: \.isDigit), end = rest[digits.endIndex...]
            if digits.count >= 3 || !digits.isEmpty && end.first.map({ "!@#$".utf8.contains($0) }) == true, end.allSatisfy({ "!@#$%&*".utf8.contains($0) }) {
                return true
            }
        }
        if name.count >= 3, name.dropFirst().allSatisfy(\.isLower) {
            let signs = rest.prefix { "!@$*&".utf8.contains($0) }, digits = rest[signs.endIndex...].prefix(while: \.isDigit)
            let isYear = digits.count == 4 && (digits.starts(with: "19".utf8) || digits.starts(with: "20".utf8))
            // "width*100" and "postgresql@16" are of a program and of a package.
            let isOfCode = name[0].isLower && digits.endIndex == bytes.endIndex
                && (signs.elementsEqual("*".utf8) && !isYear || signs.elementsEqual("@".utf8) && digits.count == 2)
            if !signs.isEmpty, !isOfCode, digits.count >= 2, rest[digits.endIndex...].allSatisfy({ "!@#$%&*".utf8.contains($0) }) { return true }
            let year = rest.prefix(while: \.isDigit), end = rest[year.endIndex...]
            // "Figura10*"
            let isPart = year.count <= 3 && parts.contains(String(decoding: name, as: UTF8.self).lowercased())
            if name[0].isUpper, !isPart, year.count >= 2, (1...2).contains(end.count), end.allSatisfy({ "!@#$%&*".utf8.contains($0) }) { return true }
        }
        guard bytes.contains(where: { "@$!".utf8.contains($0) }) || word.prefix(8).lowercased() == "passw0rd" else { return false }
        let plain = String(word.lowercased().map { ["@": "a", "0": "o", "1": "i", "3": "e", "$": "s", "5": "s", "!": "i"][$0] ?? $0 })
        return ["password", "passw", "senha", "qwerty", "admin", "letmein"].contains(where: plain.contains)
            && !word.lowercased().contains("password") && !word.lowercased().contains("senha")
    }

    private static let greetings: Set<String> = [
        "password", "welcome", "bemvindo", "senha", "mudar", "qwerty", "passwort", "bienvenido", "willkommen", "benvenuto",
    ]

    /// What has a number in a document or in a building, and a sign for a note.
    private static let parts: Set<String> = [
        "figura", "capitulo", "tabela", "quadro", "grafico", "anexo", "item", "nota", "pagina", "secao", "etapa", "passo", "fase", "aula", "turma", "sala",
        "grupo", "semana", "dia", "lote", "questao", "figure", "chapter", "table", "section", "appendix", "page", "note", "step", "level", "part", "week",
        "day", "group", "room", "question", "exercise", "tabla", "tableau", "abbildung", "kapitel", "tabelle", "seite",
    ]

    /// "gato2024", "Mudar@123", "tangerine42": a word and what the site asked for besides. People call classes, rooms and
    /// campaigns that too, so this only counts with something around it that says password.
    static func isMadeUp(_ word: Substring) -> Bool {
        let bytes = word.utf8, name = bytes.prefix(while: \.isLetter), rest = bytes[name.endIndex...]
        let signs = rest.prefix { "!@$%&*".utf8.contains($0) }, digits = rest[signs.endIndex...].prefix(while: \.isDigit), end = rest[digits.endIndex...]
        guard name.count >= 3, name.dropFirst().allSatisfy(\.isLower), (6...40).contains(bytes.count), signs.count <= 2, digits.count >= 2, end.count <= 2,
              end.allSatisfy({ "!@#$%&*".utf8.contains($0) })
        else { return looksRight(String(word)) }
        return !things.contains(word[..<name.endIndex].lowercased())
    }

    /// What is called by a word and a number, and is found near the word "password".
    private static let things: Set<String> = [
        "sha", "base", "hash", "aes", "rsa", "utf", "int", "uint", "float", "argon", "bcrypt", "oauth", "http", "python", "office", "microsoft", "windows",
        "iphone", "ipad", "ios", "macos", "android", "galaxy",
    ]

    // MARK: What is not a password

    private static func isOrdinary(_ word: String, _ shape: WordShape) -> Bool {
        if word.contains("://") || word.contains("%20") || word.contains("@sha256:") || isAccount(word) { return true }
        let lowercased = word.lowercased()
        if starts.contains(where: lowercased.hasPrefix) || isUUID(word) || isFile(lowercased) || isCode(word, shape) { return true }
        return isName(word, shape) || isVersion(word) || isPackage(word) || isCell(word) || isQuery(word) || isPath(word) || isWallet(word)
            || isDrawing(word) || isIdentifier(word) || isSequence(word) || isFormula(word)
    }

    /// getUserById2: words one after the other, each with its capital, and a short number at the end.
    private static func isIdentifier(_ word: String) -> Bool {
        let bytes = Array(word.utf8), name = bytes.prefix(while: \.isLetter), digits = bytes[name.endIndex...]
        guard (1...2).contains(digits.count), digits.allSatisfy(\.isDigit), name.last?.isLower == true else { return false }
        let capitals = name.indices.filter { name[$0].isUpper }
        return capitals.count >= 2 && capitals[0] != 1 && zip(capitals, capitals.dropFirst()).allSatisfy { $1 - $0 >= 2 }
    }

    /// NM_000546.6:c.743G>A, as genes and their changes are called.
    private static func isSequence(_ word: String) -> Bool {
        let bytes = Array(word.utf8.prefix(9))
        return bytes.count == 9 && "NXWA".utf8.contains(bytes[0]) && bytes[1].isUpper && bytes[2] == UInt8(ascii: "_") && bytes[3...].allSatisfy(\.isDigit)
    }

    /// NaHCO3+CH3COOH: nothing but elements and how many of each, in more than one part.
    private static func isFormula(_ word: String) -> Bool {
        let parts = word.utf8.split { "+=>-.".utf8.contains($0) }
        return parts.count > 1 && parts.allSatisfy { part in
            var index = part.startIndex
            // 2H2O
            while index < part.endIndex, part[index].isDigit { part.formIndex(after: &index) }
            guard index < part.endIndex else { return false }
            while index < part.endIndex {
                let rest = part[index...]
                if let second = rest.dropFirst().first, second.isLower {
                    guard elements.contains(String(decoding: rest.prefix(2), as: UTF8.self)) else { return false }
                    index = part.index(index, offsetBy: 2)
                } else {
                    guard rest[index].isDigit || "()HBCNOFPSKVIWUY".utf8.contains(rest[index]) else { return false }
                    part.formIndex(after: &index)
                }
            }
            return true
        }
    }

    private static let elements: Set<String> = [
        "He", "Li", "Be", "Ne", "Na", "Mg", "Al", "Si", "Cl", "Ar", "Ca", "Ti", "Cr", "Mn", "Fe", "Co", "Ni", "Cu", "Zn", "Ga", "Ge", "As", "Se", "Br",
        "Kr", "Sr", "Zr", "Mo", "Pd", "Ag", "Cd", "Sn", "Sb", "Te", "Cs", "Ba", "Pt", "Au", "Hg", "Tl", "Pb", "Bi",
    ]

    /// react@18.3.1, @nocthly/kit@^1.2.3-rc.1, github.com/Masterminds/semver@v3.2.1
    private static func isPackage(_ word: String) -> Bool {
        guard let at = word.lastIndex(of: "@"), at != word.startIndex else { return false }
        let name = word[..<at].utf8, version = word[word.index(after: at)...].drop { "^~v".contains($0) }.split(separator: ".")
        return version.count >= 3 && version.prefix(2).allSatisfy { $0.utf8.allSatisfy(\.isDigit) } && name.contains(where: \.isLower)
            && name.allSatisfy { $0.isAlphanumeric || "@/-_.".utf8.contains($0) }
    }

    /// Where bitcoins and what goes through Tron are sent to: people give it out to be paid. The key that opens it starts
    /// with other letters and is longer.
    private static func isWallet(_ word: String) -> Bool {
        guard (33...34).contains(word.utf8.count), let first = word.first, "13T".contains(first) else { return false }
        return word.utf8.allSatisfy { $0.isAlphanumeric && !"0OIl".utf8.contains($0) }
    }

    /// M12,2C6.48,2,2,6.48,2,12s4.48,10,10,10
    private static func isDrawing(_ word: String) -> Bool {
        let bytes = Array(word.utf8)
        return (bytes[0] | 0x20) == UInt8(ascii: "m") && bytes.allSatisfy { $0.isDigit || "MmLlHhVvCcSsQqTtAaZz.,-".utf8.contains($0) }
            && bytes.count(where: \.isDigit) > bytes.count(where: \.isLetter)
    }

    /// lat=-23.55&lng=-46.63, ?tab=code&q=Nocthly2, spotify:track:6rqhFgbbKwnb9MLmUQDhG6
    private static func isQuery(_ word: String) -> Bool {
        let parts = word.drop { $0 == "?" }.split(separator: "&", omittingEmptySubsequences: false)
        if parts.count > 1, parts.allSatisfy({ part in
            let name = part.utf8.prefix { $0.isAlphanumeric || $0 == UInt8(ascii: "_") }
            return !name.isEmpty && name.endIndex != part.endIndex && part[name.endIndex] == "="
        }) { return true }
        let names = word.split(separator: ":", omittingEmptySubsequences: false)
        return names.count > 2 && names.prefix(2).allSatisfy { $0.utf8.count >= 3 && $0.utf8.allSatisfy(\.isLower) }
    }

    /// iPadOS18.2b3, Nocthly-1.4.0-beta2
    private static func isVersion(_ word: String) -> Bool {
        let bytes = word.utf8, name = bytes.prefix { $0.isLetter || $0 == UInt8(ascii: "-") }
        let number = bytes[name.endIndex...], numbers = number.split(separator: UInt8(ascii: "."))
        return numbers.count > 1 && numbers.dropLast().allSatisfy { $0.allSatisfy(\.isDigit) }
            && number.allSatisfy { $0.isDigit || $0.isLower || ".-+".utf8.contains($0) } && number.count(where: \.isLower) <= 5
    }

    /// Sheet1!$A$1:$B$20
    private static func isCell(_ word: String) -> Bool {
        let parts = word.split(separator: "!", omittingEmptySubsequences: false)
        return parts.count == 2 && WordShape(parts[0]).averageRun >= 3 && !parts[1].isEmpty
            && parts[1].utf8.allSatisfy { $0.isUpper || $0.isDigit || "$:".utf8.contains($0) } && parts[1].utf8.contains(where: \.isDigit)
    }

    /// #BlackFriday2026, #F4511E, @maria2026, $HOME_DIR2, --max-Old-Size2, !isAdmin
    private static func isName(_ word: String, _ shape: WordShape) -> Bool {
        guard let first = word.utf8.first, "#@$%-.".utf8.contains(first) || first == UInt8(ascii: "!") && !shape.hasDigit else { return false }
        let rest = word.utf8.dropFirst()
        return rest.allSatisfy { $0.isAlphanumeric || "_-./".utf8.contains($0) } && shape.averageRun >= 2.7
            // $utf8_byte_string
            && (shape.vowelShare >= 0.25 || first == UInt8(ascii: "$"))
            || rest.count == 6 && rest.allSatisfy(\.isHex)
    }

    private static let starts = [
        "www.", "usb", "w/\"", "mailto:", "tel:", "data:", "urn:", "magnet:", "geo:", "~/", "./", "../", "\\\\", "=", "r$", "us$", "0x", "rgb", "hsl", "sha1-", "sha256-", "sha384-", "sha512-", "sha1:", "sha256:", "sha512:", "md5:",
        // What services call their customers, orders and requests. It says who, and opens nothing.
        "cus_", "pi_", "ch_", "pm_", "price_", "prod_", "sub_", "in_", "evt_", "acct_", "txn_", "seti_", "user_", "org_", "team_", "prj_", "dpl_",
        "msg_", "asst_", "thread_", "run_", "req_", "resp_", "chatcmpl-", "call_", "toolu_",
        // The public half of an SSH key, which is made to be handed out: ed25519, ecdsa, and both of a security key.
        "aaaac3nza", "aaaae2vjz", "aaaagnnrl", "aaaainnrl",
    ]

    /// maria@example.com:Summer2026!, as lists of accounts are written.
    static func isAccountWithPassword(_ word: String) -> Bool {
        guard let at = word.firstIndex(of: "@"), let colon = word[at...].firstIndex(of: ":") else { return false }
        return isAccount(word[..<colon]) && looksRight(String(word[word.index(after: colon)...]))
    }

    /// maria@example.com:gato2024. A folder of another computer is written the same way, so the address has to be one of e-mail:
    /// `ana@host.example.com:backup2024` has a machine in it.
    static func isAccountWithSimplePassword(_ word: String) -> Bool {
        guard let at = word.firstIndex(of: "@"), let colon = word[at...].firstIndex(of: ":"), isAccount(word[..<colon]) else { return false }
        let labels = word[word.index(after: at)..<colon].split(separator: ".")
        return (labels.count == 2 || labels.count == 3 && labels[1].count <= 3 && labels[2].count == 2) && isMadeUp(word[word.index(after: colon)...])
    }

    /// maria@example.com, deploy@Server01, @maria2024@mastodon.social, ana@10.0.0.2
    static func isAccount(_ word: some StringProtocol) -> Bool {
        let parts = word.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, let host = parts.last, !parts[0].isEmpty else { return false }
        guard host.utf8.allSatisfy({ $0.isAlphanumeric || ".-:".utf8.contains($0) }) else { return false }
        let labels = host.prefix { $0 != ":" }.split(separator: ".", omittingEmptySubsequences: false)
        guard let first = labels.first?.utf8.first, let end = labels.last?.utf8, first.isLetter else {
            return labels.count == 4 && labels.allSatisfy { (1...3).contains($0.utf8.count) && $0.utf8.allSatisfy(\.isDigit) }
        }
        // With a domain it is an address. Without one it is a machine, if both sides read as names.
        return labels.count > 1 ? end.count >= 2 && end.allSatisfy(\.isLetter) : WordShape(parts[0]).averageRun >= 3 && WordShape(host).averageRun >= 3
    }

    private static func isUUID(_ word: String) -> Bool {
        let groups = word.trimmingCharacters(in: ["{", "}"]).split(separator: "-", omittingEmptySubsequences: false)
        return groups.map(\.utf8.count) == [8, 4, 4, 4, 12] && groups.allSatisfy { $0.utf8.allSatisfy(\.isHex) }
    }

    private static func isFile(_ word: String) -> Bool {
        guard let dot = word.lastIndex(of: "."), dot != word.startIndex else { return false }
        return endings.contains(word[word.index(after: dot)...])
    }

    private static let endings: Set<Substring> = [
        "pdf", "png", "jpg", "jpeg", "heic", "gif", "webp", "svg", "tiff", "psd", "ai", "fig", "sketch", "mp3", "mp4", "m4a", "m4v", "mov", "wav",
        "aac", "mkv", "zip", "dmg", "pkg", "tar", "gz", "7z", "rar", "txt", "md", "rtf", "csv", "tsv", "json", "xml", "yml", "yaml", "toml", "ini",
        "plist", "html", "htm", "css", "js", "ts", "tsx", "jsx", "mjs", "py", "rb", "go", "rs", "swift", "java", "kt", "c", "h", "m", "mm", "cpp",
        "cs", "php", "sh", "sql", "log", "lock", "ipynb", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "epub", "app",
        "ttf", "otf", "woff", "woff2", "ics", "eml", "xcodeproj", "sqlite", "apk", "ipa", "exe", "iso", "bak", "com", "br", "org", "net", "io", "dev",
    ]

    /// Pieces of code: `items[0].name`, `Array<Int32>`, `a1==B2`, `$0.isDone`.
    private static func isCode(_ word: String, _ shape: WordShape) -> Bool {
        if signs.contains(where: word.contains) { return true }
        if pairs.contains(where: { start, end in word.range(of: start).map { word[$0.upperBound...].contains(end) } ?? false }) { return true }
        // fill="#2684FC", color:#2684FC
        let attribute = word.utf8.prefix { $0.isLower || $0 == UInt8(ascii: "-") }
        if !attribute.isEmpty, ["=\"", "='", ":#"].contains(where: word[attribute.endIndex...].hasPrefix) { return true }
        guard shape.averageRun >= 1.4 else { return false }
        // The end of a word can be the end of something in base64.
        if ["==", "+=", "&&", "||", "!="].contains(where: word.dropLast(2).contains) { return true }
        let bytes = Array(word.utf8)
        if bytes.indices.contains(where: { bytes[$0] == UInt8(ascii: ".") && bytes[($0 + 1)...].prefix(while: \.isLower).count >= 3 }) { return true }
        // A name right before a bracket.
        guard shape.averageRun >= 1.8, let bracket = bytes.firstIndex(where: { "([<".utf8.contains($0) }), bracket >= 3 else { return false }
        let name = bytes[..<bracket]
        return name[0].isLetter && name.allSatisfy { $0.isAlphanumeric || "_.".utf8.contains($0) }
            && WordShape(String(decoding: name, as: UTF8.self)).averageRun >= 2
    }

    /// What is next to each other in code, in patterns and in JSON, and hardly ever in a password.
    private static let signs = [
        "()", "[]", "{}", "({", "))", ").", "->", "=>", "::", "</", "/>", "..<", "...", "\\d", "\\s", "\\w", "\\n", "\\u", "a-z", "A-Z", "0-9",
        "\":", "\",", "${", "$(", "$0.", "$1.", "$0)", "$1)", "[$", "($", "(?", "-[", "---",
    ]

    /// `Guid("6F96…")`, `f(x)=3x^2`, `buf[i]=0xFF`. One of the two is not enough: chance puts it in a password.
    private static let pairs = [("(\"", "\")"), ("('", "')"), ("(", ")="), ("[", "]=")]

    /// Parts with slashes, dots, hyphens or underlines between them, each of them a word, a number or a short code.
    private static func isPath(_ word: String) -> Bool {
        // The folders everybody has. Below them there can be anything.
        if word.hasPrefix("/") || word.hasPrefix("$") && word.contains("/"), let top = word.split(separator: "/").first, top.count >= 3,
           WordShape(top).averageRun >= 3 { return true }
        // "src/libFLAC/*" and all that is in it.
        let word = word.hasSuffix("/*") ? String(word.dropLast(2)) : word
        let parts = word.utf8.split { "/\\-_.:,+=".utf8.contains($0) }
        guard parts.count > 1 else { return false }
        return parts.allSatisfy { part in
            guard part.allSatisfy(\.isAlphanumeric) else { return false }
            let shape = WordShape(String(decoding: part, as: UTF8.self))
            return !shape.isMixed || shape.averageRun >= 3 || shape.runs == 2
        } && WordShape(word).averageRun >= 1.5
    }
}
