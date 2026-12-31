import Foundation
import NocthlyCore

/// Tells what looks like a secret from what people copy all day. It prefers to let a doubtful one in: a history that
/// loses ordinary things is of no use, and what comes from a password manager was left out before this.
enum SecretShape {
    static func reason(for text: String) -> ClipRefusal.Reason? {
        let bytes = Array(text.utf8)
        if hasPrivateKey(bytes) { return .privateKey }
        if ServiceToken.isPresent(in: bytes) { return .token }
        if CardNumber.isPresent(in: bytes) { return .cardNumber }
        if let reason = LabelledSecret.reason(in: bytes) { return reason }
        return PasswordWord.looksRight(text) ? .looksLikePassword : nil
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
