import Foundation
import NocthlyCore

/// Tells what looks like a secret from what people copy all day. It prefers to let a doubtful one in: a history that
/// loses ordinary things is of no use, and what comes from a password manager was left out before this.
enum SecretShape {
    static func reason(for text: String) -> ClipRefusal.Reason? {
        let bytes = plain(text)
        if hasPrivateKey(bytes) { return .privateKey }
        if ServiceToken.isPresent(in: bytes) { return .token }
        if CardNumber.isPresent(in: bytes) { return .cardNumber }
        if let reason = LabelledSecret.reason(in: bytes) ?? RecoveryKey.reason(in: bytes) { return reason }
        return OneTimeCode.isPresent(in: bytes) || areCredentials(bytes) ? .looksLikePassword : nil
    }

    /// Pages write a space that does not break a line between the groups of a number or a key.
    private static func plain(_ text: String) -> [UInt8] {
        var bytes = Array(text.utf8)
        for space in ["\u{a0}", "\u{202f}"] as [StaticString] {
            var start = 0, parts: [ArraySlice<UInt8>] = []
            while let found = bytes.firstRange(of: space, from: start) {
                parts.append(bytes[start..<found.lowerBound])
                start = found.upperBound
            }
            if start > 0 { bytes = Array((parts + [bytes[start...]]).joined(separator: [0x20])) }
        }
        return bytes
    }

    /// One password, some of them, or one with the e-mail it belongs to.
    private static func areCredentials(_ bytes: [UInt8]) -> Bool {
        guard bytes.count <= 1_000 else { return false }
        let words = bytes.split(whereSeparator: \.isBlank).map { String(decoding: $0, as: UTF8.self) }
        let secrets = words.count(where: PasswordWord.looksRight)
        if secrets > 0, secrets == words.count { return true }
        if !words.isEmpty, words.allSatisfy(PasswordWord.isAccountWithSimplePassword) { return true }
        guard words.count <= 8 else { return false }
        return secrets > 0 && words.contains(where: PasswordWord.isAccount) || words.contains(where: PasswordWord.isAccountWithPassword)
    }

    /// The first line of a private key is enough, whatever its kind.
    private static func hasPrivateKey(_ bytes: [UInt8]) -> Bool {
        var start = 0
        while let begin = bytes.firstRange(of: "-----BEGIN ", from: start) {
            let line = bytes[begin.upperBound...].prefix(60).prefix { $0 != UInt8(ascii: "\n") }
            if String(decoding: line, as: UTF8.self).uppercased().contains("PRIVATE KEY") { return true }
            start = begin.upperBound
        }
        return bytes.firstRange(of: "PuTTY-User-Key-File-") != nil
    }
}

// MARK: - Bytes

extension [UInt8] {
    /// Where the ASCII `needle` is next.
    func firstRange(of needle: StaticString, from start: Int = 0) -> Range<Int>? {
        let length = needle.utf8CodeUnitCount
        guard length > 0, count - start >= length else { return nil }
        return needle.withUTF8Buffer { needle in
            withUnsafeBufferPointer { bytes in
                var index = start
                while index <= bytes.count - length {
                    if bytes[index] == needle[0], (1..<length).allSatisfy({ bytes[index + $0] == needle[$0] }) {
                        return index..<index + length
                    }
                    index += 1
                }
                return nil
            }
        }
    }

    /// Where `needle` is, one after the other, without those that have the same around them as the one before: what is said
    /// of one is true of the other. A megabyte of "key:key:key:" is looked at twice and not 250 thousand times.
    func places(of needle: StaticString) -> Places { Places(bytes: self, needle: needle) }

    struct Places: Sequence, IteratorProtocol {
        /// How far around a label a rule looks, at most.
        static let reach = 500

        let bytes: [UInt8]
        let needle: StaticString
        private var last: Range<Int>?

        init(bytes: [UInt8], needle: StaticString) {
            self.bytes = bytes
            self.needle = needle
        }

        mutating func next() -> Range<Int>? {
            while let found = bytes.firstRange(of: needle, from: last?.upperBound ?? 0) {
                defer { last = found }
                guard let last, isAlike(last, found) else { return found }
            }
            return nil
        }

        /// Both have to be far from the ends: a short text would be around the two of them, whole, and in another place of each.
        private func isAlike(_ last: Range<Int>, _ found: Range<Int>) -> Bool {
            guard last.lowerBound >= Self.reach, found.upperBound + Self.reach <= bytes.count else { return false }
            return bytes.withUnsafeBytes { bytes in
                guard let start = bytes.baseAddress else { return false }
                return memcmp(start + last.lowerBound - Self.reach, start + found.lowerBound - Self.reach, found.count + 2 * Self.reach) == 0
            }
        }
    }
}

extension UInt8 {
    var isDigit: Bool { self >= 0x30 && self <= 0x39 }
    var isUpper: Bool { self >= 0x41 && self <= 0x5A }
    var isLower: Bool { self >= 0x61 && self <= 0x7A }
    var isLetter: Bool { isUpper || isLower }
    var isAlphanumeric: Bool { isLetter || isDigit }
    var isHex: Bool { isDigit || (self >= 0x61 && self <= 0x66) || (self >= 0x41 && self <= 0x46) }
    /// Between words: spaces, line ends and controls.
    var isBlank: Bool { self <= 0x20 }
}
