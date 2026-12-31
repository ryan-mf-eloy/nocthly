import Foundation
import NocthlyCore

/// What gives an account or a wallet back to whoever has it: recovery phrases, backup codes, licence keys, and what an
/// authenticator is set up with. None of it looks like a password, since it is made to be written on paper.
enum RecoveryKey {
    static func reason(in bytes: [UInt8]) -> ClipRefusal.Reason? {
        if hasPhrase(bytes) { return .privateKey }
        return hasSetupLink(bytes) || hasGroups(bytes) || areBackupCodes(bytes) ? .token : nil
    }

    // MARK: Phrases

    /// Twelve or more words of one list, one after the other, numbered or not.
    private static func hasPhrase(_ bytes: [UInt8]) -> Bool {
        var index = 0, counts = [Int](repeating: 0, count: RecoveryWords.listCount), isCounting = false
        var recent: [ArraySlice<UInt8>] = []
        func reset() {
            guard isCounting else { return }
            for list in counts.indices { counts[list] = 0 }
            isCounting = false
            recent = []
        }
        while index < bytes.count {
            let byte = bytes[index]
            // The wide space of Japanese.
            if byte == 0xE3, bytes[index...].starts(with: [0xE3, 0x80, 0x80]) { index += 3; continue }
            guard byte.isLetter || byte >= 0x80 else {
                if !byte.isBlank, !byte.isDigit, !".):".utf8.contains(byte) { reset() }
                index += 1
                continue
            }
            var end = index
            while end < bytes.count, bytes[end].isLetter || bytes[end] >= 0x80, !(bytes[end] == 0xE3 && bytes[end...].starts(with: [0xE3, 0x80, 0x80])) { end += 1 }
            let word = bytes[index..<end], lists = RecoveryWords.lists(with: word)
            index = end
            guard lists != 0 else { reset(); continue }
            isCounting = true
            if recent.count == 12 { recent.removeFirst() }
            recent.append(word)
            for list in counts.indices { counts[list] = lists & 1 << list == 0 ? 0 : counts[list] + 1 }
            // A column that says "open" in every row is of a sheet.
            if counts.contains(where: { $0 >= 12 }), Set(recent).count >= 6 { return true }
        }
        return false
    }

    // MARK: Authenticators and networks

    /// What is inside the square code of an authenticator, and of a Wi-Fi with a password.
    private static func hasSetupLink(_ bytes: [UInt8]) -> Bool {
        if bytes.firstRange(of: "otpauth://") != nil || bytes.firstRange(of: "otpauth-migration://") != nil { return true }
        guard let start = bytes.firstRange(of: "WIFI:"), let password = bytes.firstRange(of: ";P:", from: start.upperBound) else { return false }
        return password.upperBound < bytes.count && bytes[password.upperBound] != UInt8(ascii: ";")
    }

    // MARK: Groups

    private static func hasGroups(_ bytes: [UInt8]) -> Bool {
        var index = 0
        /// Words of four with a space between them, and pairs of one size in lines or in columns.
        var spaced: [ArraySlice<UInt8>] = [], pairs: [ArraySlice<UInt8>] = []
        while let start = bytes[index...].firstIndex(where: { !$0.isBlank }) {
            let word = bytes[start...].prefix { !$0.isBlank }
            if isSetupKey(word) || isKey(word.split(separator: UInt8(ascii: "-"), omittingEmptySubsequences: false)) { return true }
            if spaced.last?.count != word.count || start != index + 1 || bytes[index] != UInt8(ascii: " ") {
                if isSetupKey(in: spaced) || isLongKey(spaced) { return true }
                spaced = []
            }
            if word.count == 4 { spaced.append(word) }
            if !isPair(word) || pairs.last.map({ $0.count != word.count }) == true { pairs = [] }
            if isPair(word) { pairs.append(word) }
            if pairs.count >= 4, isByChance(pairs.suffix(4)) { return true }
            index = word.endIndex
        }
        return isSetupKey(in: spaced) || isLongKey(spaced) || isAppPassword(bytes)
    }

    private static let groupSizes = 4...6

    /// "ABCD-12EF-…" of a disk or a licence, 48 digits of BitLocker, "jbsw-y3dp-…" of an authenticator. With spaces instead
    /// it is a list of flights or of subjects, the fingerprint of a key or a table in hexadecimal.
    private static func isKey(_ groups: [ArraySlice<UInt8>]) -> Bool {
        guard groups.count >= 4, let size = groups.first?.count, groupSizes.contains(size),
              groups.allSatisfy({ $0.count == size && $0.allSatisfy(\.isAlphanumeric) })
        else { return false }
        let hasLower = groups.contains { $0.contains(where: \.isLower) }, hasUpper = groups.contains { $0.contains(where: \.isUpper) }
        guard hasLower != hasUpper else { return !hasLower && size == 6 && groups.count == 8 }
        if hasUpper, groups.count >= 5 { return groups.count { $0.contains(where: \.isDigit) && $0.contains(where: \.isLetter) } >= 2 }
        return isSetupKey(in: groups)
    }

    /// "jbsw y3dp ehpk 3pxp"
    private static func isSetupKey(in groups: [ArraySlice<UInt8>]) -> Bool {
        let letters = groups.joined().filter(\.isLetter)
        return groups.count >= 4 && groups.allSatisfy { $0.count == 4 && $0.allSatisfy(isBase32) }
            && (letters.allSatisfy(\.isLower) || letters.allSatisfy(\.isUpper)) && groups.count(where: hasDigitBeforeLetter) >= 2
            && placesOfDigits(in: groups) > 1
    }

    /// "VJPV 0H4K 7YMC …" of Firefox, "EsTc 5rr1 4dhL …" of Matrix. "10Hz 1kHz" are measures, and in hexadecimal it is the
    /// fingerprint of a key.
    private static func isLongKey(_ groups: [ArraySlice<UInt8>]) -> Bool {
        guard groups.count >= 8, groups.allSatisfy({ $0.allSatisfy(\.isAlphanumeric) }), !groups.allSatisfy({ $0.allSatisfy(\.isHex) }),
              placesOfDigits(in: groups) > 2
        else { return false }
        return groups.count(where: hasDigitBeforeLetter) >= 2 && groups.count { zip($0, $0.dropFirst()).contains { $0.isLetter && $1.isDigit } } >= 2
    }

    /// "B22A B23A C24B D25C" of a list have them always in the same.
    private static func placesOfDigits(in groups: [ArraySlice<UInt8>]) -> Int { Set(groups.map { $0.map(\.isDigit) }).count }

    /// "JBSWY3DPEHPK3PXP", in the sizes that authenticators use.
    private static func isSetupKey(_ word: ArraySlice<UInt8>) -> Bool {
        guard [16, 26, 32, 52].contains(word.count), word.allSatisfy({ $0.isUpper || isBase32($0) && $0.isDigit }) else { return false }
        return word.count(where: \.isDigit) >= 2 && WordShape(String(decoding: word, as: UTF8.self)).averageRun < 5
    }

    /// "xkqz rbvd plmw tnhc", which Google gives to an app, and nothing else with it.
    private static func isAppPassword(_ bytes: [UInt8]) -> Bool {
        guard bytes.count < 40 else { return false }
        let words = bytes.split(whereSeparator: \.isBlank)
        return words.count == 4 && words.allSatisfy { $0.count == 4 && $0.allSatisfy(\.isLower) } && words.contains { word in
            !word.contains { "aeiouy".utf8.contains($0) } && !word.elementsEqual("html".utf8) && !word.elementsEqual("http".utf8)
        }
    }

    /// The codes that are left when the phone is not, below what their page calls them: "1. 1234 5678", "bbac4560f7e6f121".
    private static func areBackupCodes(_ bytes: [UInt8]) -> Bool {
        guard bytes.count <= 2_000 else { return false }
        if areBareCodes(bytes) { return true }
        let lowercased = bytes.map { $0.isUpper ? $0 + 0x20 : $0 }
        guard titles.contains(where: { lowercased.firstRange(of: $0) != nil }) else { return false }
        let words = bytes.split(whereSeparator: \.isBlank)
        let codes = words.count { word in
            word.count >= 4 && word.contains(where: \.isDigit) && word.allSatisfy { $0.isAlphanumeric || $0 == UInt8(ascii: "-") }
        }
        return codes >= 6 && codes * 3 >= words.count
    }

    /// The same without a title: one in each line and nothing else, eight characters each. Orders, dates and telephones look like
    /// this too, but those of a list start alike or come in order.
    private static func areBareCodes(_ bytes: [UInt8]) -> Bool {
        let codes = bytes.split(whereSeparator: { $0 == 0x0A || $0 == 0x0D }).map { line -> [UInt8] in
            let words = line.split(whereSeparator: \.isBlank)
            // "1. 1234 5678"
            let rest = words.count > 1 && words[0].last == UInt8(ascii: ".") ? words.dropFirst() : words[...]
            return rest.count == 1 || rest.count == 2 && rest.allSatisfy { $0.count == 4 } ? Array(rest.joined()) : []
        }.filter { !$0.isEmpty }
        guard (8...20).contains(codes.count), codes.allSatisfy({ $0.count == 8 && $0.allSatisfy(\.isAlphanumeric) }),
              codes.count == bytes.split(whereSeparator: { $0 == 0x0A || $0 == 0x0D }).count(where: { !$0.allSatisfy(\.isBlank) }),
              Set(codes.map { $0[0] }).count >= 5
        else { return false }
        let all = codes.joined()
        if all.allSatisfy(\.isDigit) {
            let areDates = codes.allSatisfy { ["19", "20"].contains(String(decoding: $0[4..<6], as: UTF8.self)) }
            let areInOrder = zip(codes, codes.dropFirst()).allSatisfy { $0.lexicographicallyPrecedes($1) }
            return codes.count >= 10 && !areDates && !areInOrder
        }
        let shape = WordShape(String(decoding: Array(all), as: UTF8.self))
        return shape.hasDigit && shape.hasLower != shape.hasUpper && shape.averageRun < 2.6
    }

    private static let titles: [StaticString] = [
        "backup codes", "recovery codes", "digos de backup", "digos de recupera", "digos de reserva", "digos alternativos",
    ]

    /// "4f3a2-9c8d1"
    private static func isPair(_ word: ArraySlice<UInt8>) -> Bool {
        let halves = word.split(separator: UInt8(ascii: "-"), omittingEmptySubsequences: false)
        return halves.count == 2 && halves[0].count == halves[1].count && groupSizes.contains(halves[0].count)
            && halves.allSatisfy { $0.allSatisfy { $0.isLower || $0.isDigit } }
    }

    private static func isByChance(_ pairs: some Sequence<ArraySlice<UInt8>>) -> Bool {
        let shape = WordShape(String(decoding: Array(pairs.joined()), as: UTF8.self))
        // "08h00-09h40" and "10x15-20x30" have one letter, over and over.
        return shape.hasLower && shape.hasDigit && shape.averageRun < 2.6 && Set(pairs.joined().filter(\.isLetter)).count >= 4
    }

    private static func isBase32(_ byte: UInt8) -> Bool { byte.isLetter || (UInt8(ascii: "2")...UInt8(ascii: "7")).contains(byte) }

    private static func hasDigitBeforeLetter(_ word: ArraySlice<UInt8>) -> Bool {
        zip(word, word.dropFirst()).contains { $0.isDigit && $1.isLetter }
    }
}
