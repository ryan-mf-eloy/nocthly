import Foundation

/// A password as people send it to each other, with little that says so: "Senha - gato2024", "wifi password gato2024", "Login
/// e senha: ana / gato2024", or alone below the e-mail. The word itself has to be one that people make up for a password.
enum SentPassword {
    // MARK: After its name

    /// The word that goes with "senha" or "password" where no sign ties the two.
    static func value(after label: Range<Int>, in bytes: [UInt8]) -> Substring? {
        let near = bytes[label.upperBound...].prefix(160), end = near.firstIndex(where: \.isLineEnd) ?? near.endIndex
        // Most of what mentions a password has no number near it, and nothing more to look at.
        guard near.contains(where: \.isDigit) else { return nil }
        let isIntroduced = isIntroduced(label.lowerBound, in: bytes)
        guard isIntroduced || near.contains(UInt8(ascii: ":")) else { return nil }
        // Of a longer line only what is right after the name counts.
        let parts = near[..<end].split(maxSplits: 9, whereSeparator: \.isBlank), isLong = parts.count > 9
        let line = String(decoding: near[..<(isLong ? parts[9].startIndex : end)], as: UTF8.self)
        // "senhas", "password-reset", "password_2"
        guard line.first.map({ " \t*\"'`\u{2192}\u{2013}\u{2014}".contains($0) }) != false || line.hasPrefix("->") || line.hasPrefix("- ") else { return nil }
        let words = line.split(whereSeparator: \.isWhitespace).map { $0.trimming(quotes) }.filter { !$0.isEmpty }
        guard let last = words.last else {
            // Alone in its line, as in a form, with the password alone in the next one.
            guard isAlone(before: label.lowerBound, in: bytes) else { return nil }
            let next = near[end...].drop(while: \.isBlank).prefix { !$0.isLineEnd }
            return madeUp(String(decoding: next, as: UTF8.self)[...])
        }
        // "Netflix: gato2024", "é essa aqui: gato2024"
        if let colon = words.firstIndex(where: { $0.last == ":" }), colon < 5, words.indices.contains(colon + 1),
           words[..<colon].allSatisfy(isWord), words[colon] == ":" || isWord(words[colon].dropLast()), let value = madeUp(words[colon + 1]) { return value }

        guard isIntroduced, !isLong else { return nil }
        var between = words.dropLast()
        let hasSign = between.last.map(signs.contains) ?? false
        if hasSign { between.removeLast() }
        guard between.count <= 4, between.allSatisfy(isWord), between.first.map({ ties.contains($0.lowercased()) }) ?? true else { return nil }
        return madeUp(last) ?? (hasSign && last.utf8.count >= 6 && last.utf8.allSatisfy(\.isDigit) ? last : nil)
    }

    /// "Senha: flamengo", in a message. Only letters look like anything that is said of a password, so the word has to be alone
    /// after the colon, and be none of those that forms, manuals and code have there.
    static func isChosenWord(_ value: Substring, after label: Range<Int>, in bytes: [UInt8]) -> Bool {
        guard (4...24).contains(value.count), value.allSatisfy(\.isLetter), !value.dropFirst().contains(where: \.isUppercase), !bytes.contains(where: { "{}()[]<>;=\"'`|\\".utf8.contains($0) }),
              isIntroduced(label.lowerBound, in: bytes)
        else { return false }
        let line = value.base, before = line[..<value.startIndex].trimmingEnd { " *".contains($0) }
        guard before.last == ":", line[value.endIndex...].allSatisfy({ " *".contains($0) }) else { return false }
        let word = value.lowercased(), one = word.last == "s" ? String(word.dropLast()) : word
        return !states.contains(word) && !["ada", "ida", "ado", "ido", "ed", "ing", "\u{f3}ria", "\u{f3}rio", "oria", "orio"].contains(where: one.hasSuffix)
    }

    /// What is said of a password.
    private static let states = Set("""
        opcional incorreta incorreto correta correto errada errado fraca forte segura oculta nova antiga atual vazia nenhuma branco texto igual mesma
        pendente abaixo acima anexo aqui veja entrar esqueci minha senha senhas login email inv\u{e1}lida inv\u{e1}lido v\u{e1}lida m\u{e9}dia padr\u{e3}o secreta segredo
        optional incorrect correct wrong weak strong medium valid invalid none null true false string text varchar char hidden secret password passwords
        default empty missing unset unknown same below above here show hide reset forgot change token basic bearer number integer boolean object public private
        d\u{e9}bil fuerte ninguna misma obligatoire requis faible fort aucun aucune identique contrase\u{f1}a erforderlich falsch richtig schwach stark keine keines
        mudou boa \u{f3}tima hoje amanh\u{e3} bcrypt argon olvid\u{e9} vergessen pflichtfeld passwort kennwort richiesta errata debole nessuna parola wachtwoord username user usuario usu\u{e1}rio changeme example exemplo
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// Whether four digits after "senha" open something, and are not the turn of somebody who waits: with a login before
    /// them, or "do cartão" after the name.
    static func isOfSomebody(_ label: Range<Int>, in bytes: [UInt8]) -> Bool {
        if isAfterLogin(label.lowerBound, in: bytes, needsSign: true) { return true }
        let name = String(decoding: bytes[label.upperBound...].prefix(40).prefix { $0 != UInt8(ascii: ":") && !$0.isLineEnd }, as: UTF8.self)
        return name.lowercased().split(separator: " ").contains { locks.contains($0) }
    }

    /// - Parameter needsSign: "login:" counts, and "login" in a sentence does not.
    static func isAfterLogin(_ position: Int, in bytes: [UInt8], needsSign: Bool = false) -> Bool {
        let before = bytes[max(position - 80, 0)..<position].map { $0.isUpper ? $0 + 0x20 : $0 }
        return logins.contains { login in
            var start = 0
            while let found = before.firstRange(of: login, from: start) {
                start = found.upperBound
                guard found.lowerBound == 0 || !before[found.lowerBound - 1].isAlphanumeric else { continue }
                let after = before[found.upperBound...].drop { needsSign && " *".utf8.contains($0) }.first ?? 0x20
                if needsSign ? ":=-".utf8.contains(after) : !after.isAlphanumeric && after != UInt8(ascii: "_") { return true }
            }
            return false
        }
    }

    // MARK: After its login

    /// Both of them behind one name, or the password right after the e-mail.
    static func isPresent(in bytes: [UInt8], _ lowercased: [UInt8]) -> Bool {
        (logins + credentials).contains { head in
            lowercased.places(of: head).contains { ($0.lowerBound == 0 || !bytes[$0.lowerBound - 1].isAlphanumeric) && isPair(after: $0, in: bytes) }
        } || isBelowLogin(bytes)
    }

    /// "Login e senha: ana / gato2024", "User/pass: ana gato2024", "Identifiant et mot de passe: …", "Credentials: admin / Gato2024"
    private static func isPair(after head: Range<Int>, in bytes: [UInt8]) -> Bool {
        let near = bytes[head.upperBound...].prefix(120)
        guard let next = near.first, " /&+:*".utf8.contains(next), near.contains(where: \.isDigit) else { return false }
        var rest = String(decoding: near, as: UTF8.self)[...].drop { " *".contains($0) }
        var isOfBoth = false
        if let joint = ["/", "e ", "and ", "y ", "et ", "und ", "& ", "&", "+"].first(where: rest.hasPrefix) {
            let names = rest.dropFirst(joint.count).drop { " *".contains($0) }, start = names.prefix(12).lowercased()
            guard let name = ["senha", "password", "passwort", "pass", "pw", "pwd", "contrase\u{f1}a", "clave", "mot de passe", "mdp", "kennwort"]
                .first(where: start.hasPrefix)
            else { return false }
            rest = names.dropFirst(name.count)
            guard rest.first?.isLetter != true else { return false }
            rest = rest.drop { " *".contains($0) }
            isOfBoth = true
        }
        guard let sign = [":", "=", "-", "\u{2013}", "s\u{e3}o ", "are ", "\n", "\r\n"].first(where: rest.hasPrefix) else { return false }
        let lines = rest.dropFirst(sign.count).split(whereSeparator: \.isNewline).map { $0.split(whereSeparator: \.isWhitespace) }.filter { !$0.isEmpty }
        guard let first = lines.first else { return false }
        // One below the other, each alone in its line.
        if rest.first?.isNewline == true || rest.dropFirst().drop(while: { " *".contains($0) }).first?.isNewline == true {
            return isOfBoth && lines.count >= 2 && first.count == 1 && lines[1].count == 1 && madeUp(lines[1][0]) != nil
        }
        let words = first.filter { !signs.contains($0) && !["e", "and", ","].contains($0) }, hasSign = words.count < first.count
        guard words.count == 2, isOfBoth || hasSign else { return false }
        let password = words[1].trimming(quotes)
        return madeUp(password) != nil || hasSign && (LabelledSecret.isPassword(password) || isOfBoth && LabelledSecret.isFourDigits(password))
    }

    /// An e-mail, or "login: ana", and one word more: beside it, or alone in the next line.
    private static func isBelowLogin(_ bytes: [UInt8]) -> Bool {
        guard bytes.count <= 400 else { return false }
        let lines = String(decoding: bytes, as: UTF8.self).split(whereSeparator: \.isNewline)
            .map { $0.split(separator: " ").map { $0.trimming(quotes) } }.filter { !$0.isEmpty }
        guard lines.count <= 5, lines.reduce(0, { $0 + $1.count }) <= 8 else { return false }
        for (index, line) in lines.enumerated() {
            let below = lines.dropFirst(index + 1).first.flatMap { $0.count == 1 ? $0[0] : nil }
            for (place, word) in line.enumerated() where PasswordWord.isAccount(word) {
                let beside = line[(place + 1)...].drop(while: signs.contains)
                if let next = beside.isEmpty ? below : beside.count == 1 ? beside.first : nil, madeUp(next) != nil, !isName(next, of: word) { return true }
            }
            if line.count == 2, line[0].last == ":", logins.contains(where: { line[0].dropLast().lowercased().utf8.elementsEqual($0.bytes) }),
               let below, madeUp(below) != nil, !isName(below, of: line[1]) { return true }
        }
        return false
    }

    /// "ana2024", of ana@example.com, is what she is called somewhere else. Nobody is called admin.
    private static func isName(_ word: Substring, of account: Substring) -> Bool {
        if ["admin", "administrator", "root", "user", "guest"].contains(account.lowercased()) { return false }
        let name = word.prefix(while: \.isLetter).lowercased(), person = account.prefix { $0 != "@" }.lowercased()
        return person.contains(name) || name.hasPrefix(person.prefix(while: \.isLetter))
    }

    // MARK: Pieces

    static func madeUp(_ word: Substring) -> Substring? {
        let word = word.trimming(quotes).trimmingEnd { ",;.)".contains($0) }
        return PasswordWord.isMadeUp(word) ? word : nil
    }

    private static func isWord(_ word: Substring) -> Bool {
        word.last.map { $0.isLetter || $0.isNumber || $0 == "+" } == true && word.allSatisfy { $0.isLetter || $0.isNumber || "+-.,@_'".contains($0) }
    }

    /// The name starts its line, or what comes after a sign in it, with one word before it at most: "Netflix senha", and not
    /// "to hash a password".
    private static func isIntroduced(_ position: Int, in bytes: [UInt8]) -> Bool {
        let before = bytes[max(position - 80, 0)..<position], start = before.lastIndex { $0.isLineEnd || ",;:|/(>".utf8.contains($0) } ?? before.startIndex
        let words = before[start...].split(whereSeparator: \.isBlank).count { $0.contains { $0.isAlphanumeric || $0 >= 0x80 } }
        return words <= 1 || isAfterLogin(position, in: bytes)
    }

    private static func isAlone(before position: Int, in bytes: [UInt8]) -> Bool {
        !bytes[max(position - 80, 0)..<position].reversed().prefix { !$0.isLineEnd }.contains(where: \.isAlphanumeric)
    }

    private static let quotes = "\"'`*_ "
    private static let signs: Set<Substring> = ["-", "\u{2013}", "\u{2014}", "->", "\u{2192}", "/", "|", ":", "="]
    private static let logins: [StaticString] = [
        "login", "usuario", "usu\u{e1}rio", "username", "user", "e-mail", "email", "utilisateur", "identifiant", "benutzername", "benutzer", "utente",
    ]
    private static let credentials: [StaticString] = ["credentials", "credenciais"]
    /// What may be between the name and the password when no sign is. "A senha e gato2024" is how it is typed in a hurry.
    private static let ties: Set<String> = ["do", "da", "de", "for", "wifi", "wi-fi", "nova", "atual", "e", "\u{e9}", "is", "del", "du", "della", "wlan"]
    /// What four digits open.
    private static let locks: Set<Substring> = [
        "cart\u{e3}o", "cartao", "card", "banco", "conta", "cofre", "alarme", "celular", "iphone", "app", "port\u{e3}o", "porta",
    ]
}

private extension StaticString {
    var bytes: UnsafeBufferPointer<UInt8> { UnsafeBufferPointer(start: utf8Start, count: utf8CodeUnitCount) }
}

private extension UInt8 {
    var isLineEnd: Bool { self == 0x0A || self == 0x0D }
}

private extension Substring {
    func trimming(_ unwanted: String) -> Substring { drop { unwanted.contains($0) }.trimmingEnd { unwanted.contains($0) } }
}
