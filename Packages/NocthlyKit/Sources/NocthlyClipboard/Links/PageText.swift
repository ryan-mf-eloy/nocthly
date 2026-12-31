import Foundation

/// Turns what a page has into what is shown. A site can write whatever it wants there, so what remains is one line of plain
/// words that stays in its place.
enum PageText {
    /// Bytes as text. What a page says about itself is often wrong, and what reads as UTF-8 by chance is hardly ever something
    /// else.
    static func string(_ bytes: [UInt8], charset: String?) -> String? {
        if let text = String(validating: bytes, as: UTF8.self) { return text }
        let name = charset?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        if let encoding = encodings[name] { return String(data: Data(bytes), encoding: encoding) }
        // Cut in the middle of a letter, as programs do with what is too long.
        if name == "utf-8" || name == "utf8" { return String(decoding: bytes, as: UTF8.self) }
        // What browsers do with "latin1", and with a page that says nothing.
        return String(String.UnicodeScalarView(bytes.compactMap { Unicode.Scalar((0x80...0x9F).contains($0) ? HTMLEntities.windows[Int($0) - 0x80] : UInt32($0)) }))
    }

    private static let encodings: [String: String.Encoding] = [
        "iso-8859-2": .isoLatin2, "windows-1250": .windowsCP1250, "windows-1251": .windowsCP1251, "windows-1253": .windowsCP1253, "windows-1254": .windowsCP1254,
        "iso-8859-9": .windowsCP1254, "shift_jis": .shiftJIS, "shift-jis": .shiftJIS, "x-sjis": .shiftJIS, "euc-jp": .japaneseEUC,
        // Those that Foundation only knows by number, with the ones of `CFStringEncodings`.
        "koi8-r": coreFoundation(0x0A02), "big5": coreFoundation(0x0A03), "euc-kr": coreFoundation(0x0940), "ks_c_5601-1987": coreFoundation(0x0940),
        "gb2312": coreFoundation(0x0632), "gbk": coreFoundation(0x0632), "gb18030": coreFoundation(0x0632), "windows-1255": coreFoundation(0x0505),
        "windows-1256": coreFoundation(0x0506), "windows-1257": coreFoundation(0x0507), "windows-1258": coreFoundation(0x0508), "windows-874": coreFoundation(0x041D),
    ]

    private static func coreFoundation(_ number: UInt) -> String.Encoding { .init(rawValue: 0x8000_0000 | number) }

    /// - Parameter limit: characters. What is longer is cut, since no place shows it.
    static func clean(_ text: String?, limit: Int) -> String? {
        guard let text else { return nil }
        var decoded = HTMLEntities.decoded(text)
        // Written twice by some sites: "&amp;#39;".
        if decoded.contains("&"), decoded.contains(";") { decoded = HTMLEntities.decoded(decoded) }
        var result = String.UnicodeScalarView(), isAfterSpace = true
        for scalar in decoded.unicodeScalars {
            if scalar.properties.isWhitespace || scalar.properties.generalCategory == .control {
                if !isAfterSpace { result.append(" ") }
                isAfterSpace = true
            } else if isShown(scalar) {
                result.append(scalar)
                isAfterSpace = false
            }
        }
        let line = String(result).trimmingCharacters(in: .whitespaces)
        guard line.contains(where: { $0.isLetter || $0.isNumber || $0.isSymbol }) else { return nil }
        return line.count > limit ? line.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…" : line
    }

    /// Not what turns the direction of what comes next, takes no place or belongs to a font: with those a title can look like
    /// another one, or write over what is around it. Two of them join letters in Persian and faces in emoji.
    private static func isShown(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .format: scalar.value == 0x200C || scalar.value == 0x200D
        case .privateUse, .unassigned, .surrogate: false
        // These choose how the one before them looks.
        case .nonspacingMark: true
        default: scalar.value != 0xFFFD && !scalar.properties.isDefaultIgnorableCodePoint
        }
    }
}
