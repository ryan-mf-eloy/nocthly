import Foundation

/// The UTF-16 code units the scanners look for. The whole module counts text like `NSString` does.
nonisolated enum Unit {
    static let tab: UInt16 = 0x09
    static let newline: UInt16 = 0x0A
    static let carriageReturn: UInt16 = 0x0D
    static let space: UInt16 = 0x20
    static let exclamation: UInt16 = 0x21
    static let doubleQuote: UInt16 = 0x22
    static let hash: UInt16 = 0x23
    static let singleQuote: UInt16 = 0x27
    static let openParenthesis: UInt16 = 0x28
    static let closeParenthesis: UInt16 = 0x29
    static let asterisk: UInt16 = 0x2A
    static let plus: UInt16 = 0x2B
    static let comma: UInt16 = 0x2C
    static let hyphen: UInt16 = 0x2D
    static let period: UInt16 = 0x2E
    static let slash: UInt16 = 0x2F
    static let zero: UInt16 = 0x30
    static let nine: UInt16 = 0x39
    static let colon: UInt16 = 0x3A
    static let lessThan: UInt16 = 0x3C
    static let greaterThan: UInt16 = 0x3E
    static let openBracket: UInt16 = 0x5B
    static let backslash: UInt16 = 0x5C
    static let closeBracket: UInt16 = 0x5D
    static let underscore: UInt16 = 0x5F
    static let backtick: UInt16 = 0x60
    static let lowercaseX: UInt16 = 0x78
    static let uppercaseX: UInt16 = 0x58
    static let openBrace: UInt16 = 0x7B
    static let pipe: UInt16 = 0x7C
    static let closeBrace: UInt16 = 0x7D
    static let tilde: UInt16 = 0x7E
    static let paragraphSeparator: UInt16 = 0x2029
}

nonisolated extension UInt16 {
    /// Space or tab.
    var isBlank: Bool { self == Unit.space || self == Unit.tab }

    /// Ends a paragraph for TextKit, which is what a line is here.
    var isLineBreak: Bool { self == Unit.newline || self == Unit.carriageReturn || self == Unit.paragraphSeparator }

    var isDigit: Bool { self >= Unit.zero && self <= Unit.nine }

    var isASCIIPunctuation: Bool {
        (0x21...0x2F).contains(self) || (0x3A...0x40).contains(self) || (0x5B...0x60).contains(self) || (0x7B...0x7E).contains(self)
    }

    var isASCIILetter: Bool { (0x41...0x5A).contains(self) || (0x61...0x7A).contains(self) }

    var isWhitespace: Bool {
        if self < 0x80 { return self == Unit.space || (0x09...0x0D).contains(self) }
        return Unicode.Scalar(self)?.properties.isWhitespace ?? false
    }

    /// Letters, digits, marks that combine with them, and halves of an emoji.
    var isWord: Bool {
        if self < 0x80 { return isASCIILetter || isDigit }
        guard let properties = Unicode.Scalar(self)?.properties else { return true }
        switch properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber, .letterNumber, .otherNumber, .format: return true
        default: return false
        }
    }

    var isPunctuation: Bool {
        if self < 0x80 { return isASCIIPunctuation }
        guard let properties = Unicode.Scalar(self)?.properties else { return false }
        switch properties.generalCategory {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation,
             .finalPunctuation, .otherPunctuation, .currencySymbol, .mathSymbol, .modifierSymbol, .otherSymbol: return true
        default: return false
        }
    }
}

nonisolated extension Array where Element == UInt16 {
    init(_ string: String) { self = Array(string.utf16) }

    var string: String { string(0..<count) }

    /// The same as `String(decoding:as:)`, which goes through one Unicode scalar at a time and takes milliseconds for
    /// a long note. This runs on every key.
    func string(_ range: Range<Int>) -> String {
        withUnsafeBufferPointer { units in
            String(unsafeUninitializedCapacity: range.count * 3) { bytes in
                var count = 0
                func add(_ byte: UInt32) {
                    bytes[count] = UInt8(truncatingIfNeeded: byte)
                    count += 1
                }
                var index = range.lowerBound
                while index < range.upperBound {
                    var scalar = UInt32(units[index])
                    index += 1
                    if scalar < 0x80 {
                        add(scalar)
                        continue
                    }
                    if scalar & 0xF800 == 0xD800 {
                        if scalar < 0xDC00, index < range.upperBound, units[index] & 0xFC00 == 0xDC00 {
                            scalar = 0x10000 + (scalar - 0xD800) << 10 + UInt32(units[index]) - 0xDC00
                            index += 1
                        } else {
                            // Half a character.
                            scalar = 0xFFFD
                        }
                    }
                    if scalar < 0x800 {
                        add(0xC0 | scalar >> 6)
                    } else {
                        if scalar < 0x10000 {
                            add(0xE0 | scalar >> 12)
                        } else {
                            add(0xF0 | scalar >> 18)
                            add(0x80 | scalar >> 12 & 0x3F)
                        }
                        add(0x80 | scalar >> 6 & 0x3F)
                    }
                    add(0x80 | scalar & 0x3F)
                }
                return count
            }
        }
    }

    /// How many times `unit` repeats from `position`, without going past `limit`.
    func runLength(of unit: UInt16, at position: Int, limit: Int) -> Int {
        var end = position
        while end < limit, self[end] == unit { end += 1 }
        return end - position
    }

    /// How many times `unit` repeats right before `position`.
    func runLength(of unit: UInt16, before position: Int, limit: Int) -> Int {
        var start = position
        while start > limit, self[start - 1] == unit { start -= 1 }
        return position - start
    }

    func skippingBlanks(from position: Int, limit: Int) -> Int {
        var position = position
        while position < limit, self[position].isBlank { position += 1 }
        return position
    }

    func starts(with other: [UInt16], at position: Int, limit: Int) -> Bool {
        guard position + other.count <= limit else { return false }
        for index in other.indices where self[position + index] != other[index] { return false }
        return true
    }

    /// The words of a range, whole and with their punctuation: without the space around them, and with what is left of
    /// the ones it begins or ends inside of.
    func wholeWords(_ range: Range<Int>) -> Range<Int> {
        let words = trimmingBlanks(range)
        guard !words.isEmpty else { return range }
        var lower = words.lowerBound, upper = words.upperBound
        while lower > 0, !self[lower - 1].isWhitespace { lower -= 1 }
        while upper < count, !self[upper].isWhitespace { upper += 1 }
        return lower..<upper
    }

    func trimmingBlanks(_ range: Range<Int>) -> Range<Int> {
        var lower = range.lowerBound
        var upper = range.upperBound
        while lower < upper, self[lower].isWhitespace { lower += 1 }
        while upper > lower, self[upper - 1].isWhitespace { upper -= 1 }
        return lower..<upper
    }
}

nonisolated extension Range where Bound == Int {
    init(_ range: NSRange) { self = range.location..<(range.location + range.length) }
    var nsRange: NSRange { NSRange(location: lowerBound, length: count) }

    func contains(_ other: Range<Int>) -> Bool { lowerBound <= other.lowerBound && other.upperBound <= upperBound }

    /// Whether they share a character or, for an empty range, touch.
    func touches(_ other: Range<Int>) -> Bool { lowerBound <= other.upperBound && other.lowerBound <= upperBound }
}
