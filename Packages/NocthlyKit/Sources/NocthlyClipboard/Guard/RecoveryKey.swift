import Foundation
import NocthlyCore

/// What gives an account or a wallet back to whoever has it: recovery phrases, backup codes, licence keys, and what an
/// authenticator is set up with. None of it looks like a password, since it is made to be written on paper.
enum RecoveryKey {
    static func reason(in bytes: [UInt8]) -> ClipRefusal.Reason? {
        if hasPhrase(bytes) { return .privateKey }
        return hasSetupLink(bytes) || hasGroups(bytes) ? .token : nil
    }

    // MARK: Phrases

    /// Twelve or more words of the list, one after the other, numbered or not.
    private static func hasPhrase(_ bytes: [UInt8]) -> Bool {
        var index = 0, words = 0
        while index < bytes.count {
            let byte = bytes[index]
            guard byte.isLetter else {
                if !byte.isBlank, !byte.isDigit, !".):".utf8.contains(byte) { words = 0 }
                index += 1
                continue
            }
            let word = bytes[index...].prefix(while: \.isLetter)
            words = RecoveryWords.packed(word).map(RecoveryWords.contains) == true ? words + 1 : 0
            if words == 12 { return true }
            index = word.endIndex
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
        /// Words of one size with a space between them, and pairs of one size in lines or in columns.
        var spaced: [ArraySlice<UInt8>] = [], pairs: [ArraySlice<UInt8>] = []
        while let start = bytes[index...].firstIndex(where: { !$0.isBlank }) {
            let word = bytes[start...].prefix { !$0.isBlank }
            if isSetupKey(word) || isKey(word.split(separator: UInt8(ascii: "-"), omittingEmptySubsequences: false)) { return true }
            if spaced.last?.count != word.count || start != index + 1 || bytes[index] != UInt8(ascii: " ") {
                if isKey(spaced), !isAccountOfBank(spaced) { return true }
                spaced = []
            }
            if groupSizes.contains(word.count) { spaced.append(word) }
            if !isPair(word) || pairs.last.map({ $0.count != word.count }) == true { pairs = [] }
            if isPair(word) { pairs.append(word) }
            if pairs.count >= 4, isByChance(pairs.suffix(4)) { return true }
            index = word.endIndex
        }
        return isKey(spaced) && !isAccountOfBank(spaced) || isAppPassword(bytes)
    }

    private static let groupSizes = 4...6

    /// "ABCD-12EF-…" of a disk or a licence, 48 digits of BitLocker, "jbsw y3dp …" of an authenticator.
    private static func isKey(_ groups: [ArraySlice<UInt8>]) -> Bool {
        guard groups.count >= 4, let size = groups.first?.count, groupSizes.contains(size),
              groups.allSatisfy({ $0.count == size && $0.allSatisfy(\.isAlphanumeric) })
        else { return false }
        let hasLower = groups.contains { $0.contains(where: \.isLower) }, hasUpper = groups.contains { $0.contains(where: \.isUpper) }
        guard hasLower != hasUpper else { return !hasLower && size == 6 && groups.count == 8 }
        if hasUpper, groups.count >= 5 { return groups.count { $0.contains(where: \.isDigit) && $0.contains(where: \.isLetter) } >= 2 }
        return size == 4 && groups.allSatisfy { $0.allSatisfy(isBase32) } && groups.count(where: hasDigitBeforeLetter) >= 2
    }

    /// "RO49 AAAA 1B31 0075 …", which people give out to be paid.
    private static func isAccountOfBank(_ groups: [ArraySlice<UInt8>]) -> Bool {
        guard let first = groups.first else { return false }
        return first.count == 4 && first.prefix(2).allSatisfy(\.isUpper) && first.suffix(2).allSatisfy(\.isDigit)
    }

    /// "JBSWY3DPEHPK3PXP", in the sizes that authenticators use.
    private static func isSetupKey(_ word: ArraySlice<UInt8>) -> Bool {
        guard [16, 26, 32, 52].contains(word.count), word.allSatisfy({ $0.isUpper || isBase32($0) && $0.isDigit }) else { return false }
        return word.count(where: \.isDigit) >= 2 && WordShape(String(decoding: word, as: UTF8.self)).averageRun < 5
    }

    /// "xkqz rbvd plmw tnhc", which Google gives to an app, and nothing else with it.
    private static func isAppPassword(_ bytes: [UInt8]) -> Bool {
        guard bytes.count < 40 else { return false }
        let words = bytes.split(whereSeparator: \.isBlank)
        return words.count == 4 && words.allSatisfy { $0.count == 4 && $0.allSatisfy(\.isLower) }
            && words.contains { word in !word.contains { "aeiou".utf8.contains($0) } }
    }

    /// "4f3a2-9c8d1"
    private static func isPair(_ word: ArraySlice<UInt8>) -> Bool {
        let halves = word.split(separator: UInt8(ascii: "-"), omittingEmptySubsequences: false)
        return halves.count == 2 && halves[0].count == halves[1].count && groupSizes.contains(halves[0].count)
            && halves.allSatisfy { $0.allSatisfy { $0.isLower || $0.isDigit } }
    }

    private static func isByChance(_ pairs: some Sequence<ArraySlice<UInt8>>) -> Bool {
        let shape = WordShape(String(decoding: Array(pairs.joined()), as: UTF8.self))
        return shape.hasLower && shape.hasDigit && shape.averageRun < 2.6
    }

    private static func isBase32(_ byte: UInt8) -> Bool { byte.isLetter || (UInt8(ascii: "2")...UInt8(ascii: "7")).contains(byte) }

    private static func hasDigitBeforeLetter(_ word: ArraySlice<UInt8>) -> Bool {
        zip(word, word.dropFirst()).contains { $0.isDigit && $1.isLetter }
    }
}
