import Foundation

/// "&amp;", "&#8217;" and the others that people meet in a title.
enum HTMLEntities {
    static func decoded(_ text: some StringProtocol) -> String {
        var result = "", rest = text[...]
        while let start = rest.firstIndex(of: "&") {
            result += rest[..<start]
            rest = rest[rest.index(after: start)...]
            let isNumber = rest.first == "#", body = rest.dropFirst(isNumber ? 1 : 0)
            let isHex = isNumber && body.first.map { $0 == "x" || $0 == "X" } == true
            let name = body.dropFirst(isHex ? 1 : 0).prefix { $0.isASCII && ($0.isNumber || (isHex ? $0.isHexDigit : !isNumber && $0.isLetter)) }
            let end = rest[name.endIndex...].first, isClosed = end == ";"
            // A number too long for any letter is still one.
            let known = !isNumber ? names[String(name)] : name.isEmpty ? nil : character(UInt32(name, radix: isHex ? 16 : 10) ?? .max)
            // Many forget the end, and "&copy=1" is a part of an address.
            if let known, isClosed || isNumber || end != "=" && essential.contains(String(name)) {
                result += known
                rest = rest[name.endIndex...].dropFirst(isClosed ? 1 : 0)
            } else {
                result += "&"
            }
        }
        return result + rest
    }

    /// Pages write the numbers of Windows for quotes and dashes, and browsers understand them.
    private static func character(_ code: UInt32) -> String {
        let code = (0x80...0x9F).contains(code) ? windows[Int(code) - 0x80] : code
        return Unicode.Scalar(code).map { $0.value == 0 ? "\u{FFFD}" : String(Character($0)) } ?? "\u{FFFD}"
    }

    /// What Windows-1252 has where Latin-1 has nothing to show.
    static let windows: [UInt32] = [
        0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D, 0x017D, 0x8F,
        0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D, 0x017E, 0x0178,
    ]

    private static let essential: Set<String> = ["amp", "lt", "gt", "quot", "nbsp"]

    private static let names: [String: String] = {
        // From U+00A0 to U+00FF, in order.
        let latin = """
            nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr deg plusmn sup2 sup3 acute micro para middot cedil sup1 ordm \
            raquo frac14 frac12 frac34 iquest Agrave Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute Icirc Iuml ETH Ntilde \
            Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN szlig agrave aacute acirc atilde auml aring aelig ccedil egrave \
            eacute ecirc euml igrave iacute icirc iuml eth ntilde ograve oacute ocirc otilde ouml divide oslash ugrave uacute ucirc uuml yacute thorn yuml
            """
        var names = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "ndash": "–", "mdash": "—", "lsquo": "‘", "rsquo": "’", "sbquo": "‚", "ldquo": "“",
            "rdquo": "”", "bdquo": "„", "lsaquo": "‹", "rsaquo": "›", "hellip": "…", "bull": "•", "trade": "™", "euro": "€", "dagger": "†", "Dagger": "‡",
            "permil": "‰", "prime": "′", "Prime": "″", "minus": "−", "OElig": "Œ", "oelig": "œ", "Scaron": "Š", "scaron": "š", "Yuml": "Ÿ", "ensp": " ",
            "emsp": " ", "thinsp": " ", "larr": "←", "uarr": "↑", "rarr": "→", "darr": "↓", "hearts": "♥", "star": "☆", "check": "✓", "num": "#", "vert": "|",
            "lpar": "(", "rpar": ")", "comma": ",", "colon": ":", "excl": "!", "quest": "?", "sol": "/", "period": ".", "NewLine": "\n", "Tab": "\t",
        ]
        for (index, name) in latin.split(separator: " ").enumerated() {
            names[String(name)] = Unicode.Scalar(0xA0 + UInt32(index)).map { String(Character($0)) }
        }
        return names
    }()
}
