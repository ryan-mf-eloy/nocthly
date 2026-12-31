import Foundation

/// "Seu código de verificação é 482913": what a service sends to be sure of who is there. The number alone looks like an order or
/// a room, so it is only known by what is said around it.
enum OneTimeCode {
    static func isPresent(in bytes: [UInt8]) -> Bool {
        // It comes in a message, and hardly ever in anything longer.
        guard bytes.count <= 600 else { return false }
        let codes = codes(in: bytes)
        guard !codes.isEmpty else { return false }
        let lowercased = bytes.map { $0.isUpper ? $0 + 0x20 : $0 }
        return names.contains { isBeside($0, codes, in: lowercased, reach: 60) } || looseNames.contains { isBeside($0, codes, in: lowercased, reach: 12) }
    }

    private static func isBeside(_ name: StaticString, _ codes: [Range<Int>], in bytes: [UInt8], reach: Int) -> Bool {
        bytes.places(of: name).contains { place in
            codes.contains { code in
                guard code.lowerBound >= place.upperBound else {
                    guard code.upperBound <= place.lowerBound, place.lowerBound - code.upperBound <= reach else { return false }
                    // "482913 is your verification code", "Use 482913 as your verification code"
                    let between = String(decoding: bytes[code.upperBound..<place.lowerBound], as: UTF8.self)
                    return between.split(whereSeparator: \.isWhitespace).first.map { verbs.contains($0) || ["as", "como", "-"].contains($0) } ?? false
                }
                guard code.lowerBound - place.upperBound <= reach else { return false }
                // "Security code review: PR 482913" is of something else.
                let between = String(decoding: bytes[place.upperBound..<code.lowerBound], as: UTF8.self)
                let end = between.split(whereSeparator: \.isWhitespace).last { !$0.allSatisfy { "*g-".contains($0) } }
                return end.map { $0.last == ":" || verbs.contains($0) } ?? true
            }
        }
    }

    /// Six digits, together or in two halves, and with the letter of Google before them. Some services send four or eight, but those
    /// are also years, dates and prices.
    private static func codes(in bytes: [UInt8]) -> [Range<Int>] {
        var found: [Range<Int>] = [], index = 0
        while let start = bytes[index...].firstIndex(where: \.isDigit) {
            var end = bytes[start...].prefix(while: \.isDigit).endIndex
            if end - start == 3, end + 3 < bytes.count, " -".utf8.contains(bytes[end]), bytes[(end + 1)...].prefix(while: \.isDigit).count == 3 { end += 4 }
            let count = bytes[start..<end].count(where: \.isDigit)
            let before = start > 0 ? bytes[start - 1] : 0x20, after = end < bytes.count ? bytes[end] : 0x20
            let isOfGoogle = start > 1 && before == UInt8(ascii: "-") && bytes[start - 2] == UInt8(ascii: "G")
            let isDecimal = ".,".utf8.contains(after) && end + 1 < bytes.count && bytes[end + 1].isDigit
            let isApart = isOfGoogle || !before.isAlphanumeric && !"/.,-_#$=+".utf8.contains(before)
            if count == 6, isApart, !after.isAlphanumeric, !"/-_%".utf8.contains(after), !isDecimal { found.append(start..<end) }
            index = end
        }
        return found
    }

    private static let verbs: Set<Substring> = ["\u{e9}", "is", "es", "est", "\u{e8}", "ist", "lautet", "o"]

    /// Whatever else is said, this is what it is.
    private static let names: [StaticString] = [
        "digo de verifica", "digo de seguran", "digo de confirma", "digo de autentica", "digo de login", "digo de segur", "digo de uso \u{fa}nico",
        "verification code", "security code", "confirmation code", "authentication code", "login code", "sign-in code", "one-time code",
        "one-time pass", "two-factor code", "2fa code", "code de v\u{e9}rification", "code de s\u{e9}curit\u{e9}", "code de confirmation",
        "best\u{e4}tigungscode", "sicherheitscode", "verifizierungscode", "codice di verifica", "codice di sicurezza", "codice di conferma",
    ]
    /// Said of many things, so the code has to be right beside it.
    private static let looseNames: [StaticString] = [
        "seu c\u{f3}digo \u{e9}", "seu c\u{f3}digo:", "su c\u{f3}digo es", "tu c\u{f3}digo es", "your code is", "your code:", "otp",
        "votre code est", "dein code", "ihr code", "tuo codice",
    ]
}
