import Foundation

/// A quick look at RTF: what it says, and whether it looks like more than one font in one colour.
struct RTFGlance {
    private(set) var text = ""
    private(set) var isFormatted = false

    private struct Look: Hashable {
        var font = 0
        var size = 0
        var color = 0
        var background = 0
        var isEmphasized = false
    }

    /// What is between braces keeps its own.
    private struct Group {
        var look = Look()
        /// Inside of something that is not text: the list of fonts, an image.
        var isHidden = false
        /// How many characters stand in for one that old readers do not know.
        var replacements = 1
    }

    private var group = Group()
    private var outer: [Group] = []
    private var looks: Set<Look> = []
    private var skipped = 0
    /// The first half of a character that takes two.
    private var half: UInt16?

    init(_ data: Data) {
        let bytes = [UInt8](data)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            switch byte {
            case UInt8(ascii: "{"): outer.append(group)
            case UInt8(ascii: "}"): group = outer.popLast() ?? Group()
            case UInt8(ascii: "\\"): if index < bytes.count { index = readControl(in: bytes, at: index) }
            case 0x0A, 0x0D: break
            default: append(Character(Unicode.Scalar(byte)))
            }
        }
        if looks.count > 1 { isFormatted = true }
    }

    private mutating func append(_ character: Character) {
        guard skipped == 0 else { skipped -= 1; return }
        guard !group.isHidden else { return }
        text.append(character)
        guard !character.isWhitespace else { return }
        looks.insert(group.look)
        if group.look.isEmphasized { isFormatted = true }
    }

    /// - Returns: where to go on.
    private mutating func readControl(in bytes: [UInt8], at start: Int) -> Int {
        let first = bytes[start]
        guard first.isLetter else {
            switch first {
            case UInt8(ascii: "'"):
                let code = String(decoding: bytes[(start + 1)...].prefix(2), as: UTF8.self)
                if let byte = UInt8(code, radix: 16) { append(Self.character(byte)) }
                return min(start + 3, bytes.count)
            // What comes next is for those who know it.
            case UInt8(ascii: "*"): group.isHidden = true
            case UInt8(ascii: "~"): append("\u{a0}")
            case UInt8(ascii: "_"): append("-")
            case 0x0A, 0x0D: append("\n")
            case UInt8(ascii: "\\"), UInt8(ascii: "{"), UInt8(ascii: "}"): append(Character(Unicode.Scalar(first)))
            default: break
            }
            return start + 1
        }
        var end = start
        while end < bytes.count, bytes[end].isLetter { end += 1 }
        let word = String(decoding: bytes[start..<end], as: UTF8.self)
        let digits = end
        if end < bytes.count, bytes[end] == UInt8(ascii: "-") { end += 1 }
        while end < bytes.count, bytes[end].isDigit { end += 1 }
        let number = Int(String(decoding: bytes[digits..<end], as: UTF8.self))
        // One space belongs to the word.
        if end < bytes.count, bytes[end] == 0x20 { end += 1 }
        read(word, number)
        return end
    }

    private static let hidden: Set<String> = [
        "fonttbl", "colortbl", "stylesheet", "info", "listtable", "listoverridetable", "header", "footer", "generator", "themedata", "expandedcolortbl",
    ]

    private mutating func read(_ word: String, _ number: Int?) {
        switch word {
        case _ where Self.hidden.contains(word): group.isHidden = true
        case "f": group.look.font = number ?? 0
        case "fs": group.look.size = number ?? 0
        case "cf": group.look.color = number ?? 0
        case "cb", "highlight", "chshdng": group.look.background = number ?? 0
        case "b", "i", "strike": group.look.isEmphasized = number != 0
        case "ul": group.look.isEmphasized = number != 0
        case "ulnone": group.look.isEmphasized = false
        case "plain": group.look = Look()
        case "par", "line", "row": append("\n")
        case "tab", "cell": append("\t")
        case "emdash": append("\u{2014}")
        case "endash": append("\u{2013}")
        case "bullet": append("\u{2022}")
        case "lquote": append("\u{2018}")
        case "rquote": append("\u{2019}")
        case "ldblquote": append("\u{201c}")
        case "rdblquote": append("\u{201d}")
        case "uc": group.replacements = number ?? 1
        case "u":
            // Written as a signed number of 16 bits, in halves above that.
            guard let number else { break }
            appendUnit(UInt16(truncatingIfNeeded: number))
            skipped = group.replacements
        case "pict":
            isFormatted = true
            group.isHidden = true
        // A link, a table, a list.
        case "field", "trowd", "listtext", "pntext": isFormatted = true
        default: break
        }
    }

    private mutating func appendUnit(_ unit: UInt16) {
        if UTF16.isLeadSurrogate(unit) { half = unit; return }
        let units = [half, unit].compactMap { $0 }
        half = nil
        for character in String(decoding: units, as: UTF16.self) { append(character) }
    }

    /// Windows-1252, the one everybody writes.
    private static func character(_ byte: UInt8) -> Character {
        String(data: Data([byte]), encoding: .windowsCP1252)?.first ?? Character(Unicode.Scalar(byte))
    }
}
