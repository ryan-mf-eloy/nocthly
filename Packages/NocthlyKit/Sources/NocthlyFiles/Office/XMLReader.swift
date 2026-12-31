import NocthlyCore

/// Walks through the XML of an Office file, one piece at a time.
///
/// It knows nothing of entities a document declares, nor of anything outside it, because Office files may not have a
/// DOCTYPE and one that does is refused: nothing in it can multiply or reach a file or an address. A document that was cut
/// at a limit just ends.
struct XMLReader {
    struct Element {
        /// Without its prefix, which every program chooses.
        let name: String
        fileprivate let attributes: ArraySlice<UInt8>

        /// - Parameter name: "val", or "r:id" for one that must have a prefix, whatever it is.
        subscript(name: String) -> String? {
            let needsPrefix = name.contains(":"), wanted = name.split(separator: ":").last.map(String.init) ?? name
            var rest = attributes
            while let equals = rest.firstIndex(of: UInt8(ascii: "=")) {
                let key = rest[..<equals].split(whereSeparator: XMLReader.isSpace).last ?? []
                let value = rest[(equals + 1)...].drop(while: XMLReader.isSpace)
                guard let quote = value.first, quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'"),
                      let end = value.dropFirst().firstIndex(of: quote) else { return nil }
                let hasPrefix = key.contains(UInt8(ascii: ":"))
                if XMLReader.local(key) == wanted, hasPrefix || !needsPrefix { return XMLReader.decoded(value[(value.startIndex + 1)..<end]) }
                rest = value[(end + 1)...]
            }
            return nil
        }
    }

    enum Piece {
        case start(Element)
        case end(String)
        case text(String)
    }

    private let bytes: [UInt8]
    private var position = 0
    /// Of an element that opens and closes in one tag.
    private var pendingEnd: String?
    private let pace: Pace
    private var count = 0

    init(_ bytes: [UInt8], pace: Pace = Pace()) throws {
        self.pace = pace
        switch (bytes.first, bytes.dropFirst().first) {
        case (0xFF?, 0xFE?), (0xFE?, 0xFF?): self.bytes = Array(TextDecoding.text(bytes).utf8)
        default: self.bytes = bytes
        }
        if self.bytes.starts(with: [0xEF, 0xBB, 0xBF]) { position = 3 }
    }

    /// `nil` at the end.
    mutating func next() throws -> Piece? {
        count += 1
        if count % 4096 == 0 { try pace.check() }
        if let name = pendingEnd {
            pendingEnd = nil
            return .end(name)
        }
        while position < bytes.count {
            guard bytes[position] == UInt8(ascii: "<") else {
                let end = bytes[position...].firstIndex(of: UInt8(ascii: "<")) ?? bytes.endIndex
                defer { position = end }
                return .text(Self.decoded(bytes[position..<end]))
            }
            let rest = bytes[position...]
            if rest.starts(with: "<!--".utf8) {
                skip(past: "-->")
            } else if rest.starts(with: "<![CDATA[".utf8) {
                let start = position + 9
                skip(past: "]]>")
                return .text(String(decoding: bytes[min(start, position)..<max(start, position - 3)], as: UTF8.self))
            } else if rest.starts(with: "<?".utf8) {
                skip(past: "?>")
            } else if rest.starts(with: "<!".utf8) {
                throw FileReadingError.damaged
            } else {
                return tag()
            }
        }
        return nil
    }

    /// Goes past everything inside the element that just began.
    mutating func skipElement() throws {
        var depth = 1
        while depth > 0, let piece = try next() {
            switch piece {
            case .start: depth += 1
            case .end: depth -= 1
            case .text: break
            }
        }
    }

    // MARK: Bytes

    private mutating func tag() -> Piece? {
        // A ">" inside a value does not end the tag.
        var end = position + 1, quote: UInt8?
        while end < bytes.count {
            let byte = bytes[end]
            if let open = quote { if byte == open { quote = nil } }
            else if byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'") { quote = byte }
            else if byte == UInt8(ascii: ">") { break }
            end += 1
        }
        guard end < bytes.count else {
            position = bytes.count
            return nil
        }
        var inside = bytes[(position + 1)..<end]
        position = end + 1
        if inside.first == UInt8(ascii: "/") { return .end(Self.local(inside.dropFirst().prefix { !Self.isSpace($0) })) }
        let closes = inside.last == UInt8(ascii: "/")
        if closes { inside = inside.dropLast() }
        let name = inside.prefix { !Self.isSpace($0) }
        let element = Element(name: Self.local(name), attributes: inside.dropFirst(name.count))
        if closes { pendingEnd = element.name }
        return .start(element)
    }

    private mutating func skip(past mark: String) {
        let mark = Array(mark.utf8)
        while position < bytes.count {
            if bytes[position] == mark[0], bytes[position...].starts(with: mark) {
                position += mark.count
                return
            }
            position += 1
        }
    }

    fileprivate static func isSpace(_ byte: UInt8) -> Bool { byte == 32 || (9...13).contains(byte) }

    fileprivate static func local(_ name: ArraySlice<UInt8>) -> String {
        let start = name.lastIndex(of: UInt8(ascii: ":")).map { $0 + 1 } ?? name.startIndex
        return String(decoding: name[start...], as: UTF8.self)
    }

    /// The five names XML has by itself, and numbers. Any other stays as it is written.
    fileprivate static func decoded(_ bytes: ArraySlice<UInt8>) -> String {
        guard bytes.contains(UInt8(ascii: "&")) else { return String(decoding: bytes, as: UTF8.self) }
        return CharacterReference.replaced(in: String(decoding: bytes, as: UTF8.self)) {
            ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'"][$0]
        }
    }
}

/// "&amp;" and "&#8217;".
enum CharacterReference {
    static func replaced(in text: String, names: (String) -> String?) -> String {
        var output = "", rest = text[...]
        while let start = rest.firstIndex(of: "&") {
            output += rest[..<start]
            rest = rest[start...]
            guard let end = rest.prefix(12).firstIndex(of: ";"),
                  let character = character(rest[rest.index(after: start)..<end], names: names) else {
                output += "&"
                rest = rest.dropFirst()
                continue
            }
            output += character
            rest = rest[rest.index(after: end)...]
        }
        return output + rest
    }

    private static func character(_ name: Substring, names: (String) -> String?) -> String? {
        guard name.first == "#" else { return names(String(name)) }
        let digits = name.dropFirst()
        let number = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        return number.flatMap(Unicode.Scalar.init).map { $0.value == 0 ? "" : String(Character($0)) }
    }
}
