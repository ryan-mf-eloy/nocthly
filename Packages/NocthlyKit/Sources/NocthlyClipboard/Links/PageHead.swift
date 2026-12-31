import Foundation

/// What a page says about itself, read while it arrives so that the rest of it does not have to. Pages are read like browsers
/// do, mistakes and all, but nothing in them runs and nothing they mention is opened.
///
/// It is over at the end of the head when that had a title. Some sites only write theirs down after the page, and those are
/// read until whoever is listening has had enough.
struct PageHead {
    /// The first of each: what comes later is about pictures in the text and articles beside it.
    private(set) var meta: [String: [UInt8]] = [:]
    private(set) var title: [UInt8]?
    /// The address the others start from, when it is not the one of the page.
    private(set) var base: [UInt8]?
    private(set) var links: [String: [UInt8]] = [:]
    /// What the page says it is written in.
    private(set) var charset: String?
    private(set) var isOver = false

    private var bytes: [UInt8] = []
    private var position = 0
    private var wide: String.Encoding?

    /// Longer than any with something in it: a quote that never closes would take the rest of the page along.
    private static let longestTag = 16 * 1024
    /// How many never ended.
    private var openTags = 0
    private static let longestTitle = 8 * 1024

    init() {}

    mutating func add(_ data: some Sequence<UInt8>) {
        guard !isOver else { return }
        let isStart = bytes.count < 2
        bytes += data
        if isStart, bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]) { wide = .utf16 }
        // Two bytes for each letter are not looked at until all is here.
        if wide == nil { read(isWhole: false) }
    }

    /// Nothing else comes: what was left open is taken as it is.
    mutating func finish() {
        if let wide, !isOver {
            bytes = String(data: Data(bytes), encoding: wide).map { Array($0.utf8) } ?? []
            charset = "utf-8"
        }
        if !isOver { read(isWhole: true) }
        isOver = true
    }

    // MARK: Reading

    private mutating func read(isWhole: Bool) {
        while !isOver, let start = next(UInt8(ascii: "<"), from: position) {
            position = start
            guard let end = step(at: start, isWhole: isWhole) else { return }
            position = end
        }
        if !isOver { position = bytes.count }
    }

    /// Reads what starts with this "<", and says where to go on. `nil` when the rest of it is not here yet.
    private mutating func step(at start: Int, isWhole: Bool) -> Int? {
        guard start + 1 < bytes.count else { return isWhole ? bytes.count : nil }
        switch bytes[start + 1] {
        case UInt8(ascii: "!"):
            guard isWhole || start + 4 <= bytes.count else { return nil }
            guard bytes[start...].starts(with: "<!--".utf8) else { return after(UInt8(ascii: ">"), from: start, isWhole) }
            return bytes.firstRange(of: "-->", from: start + 2)?.upperBound ?? (isWhole ? bytes.count : nil)
        case UInt8(ascii: "?"):
            return after(UInt8(ascii: ">"), from: start, isWhole)
        case UInt8(ascii: "/"):
            guard let end = after(UInt8(ascii: ">"), from: start, isWhole) else { return nil }
            if name(at: start + 2) == "head" { endHead() }
            return end
        case let byte where byte.isLetter:
            guard let tag = tag(at: start) else {
                guard bytes.count - start > Self.longestTag else { return isWhole ? start + 1 : nil }
                // A page of nothing but open tags would take minutes if each one was looked at to its end.
                openTags += 1
                return openTags <= 32 ? start + 1 : start + Self.longestTag
            }
            // One title is enough, also when nobody closed it.
            let hasTitle = tag.name == "title" && title != nil
            guard let end = hasTitle ? tag.end : content(of: tag.name, from: tag.end, isWhole: isWhole) else { return nil }
            if tag.name == "title", title == nil { title = Array(bytes[tag.end..<end].prefix(Self.longestTitle)) }
            read(tag)
            return end
        default: return start + 1
        }
    }

    private mutating func endHead() {
        if meta["og:title"] != nil || title?.contains(where: { !$0.isBlank }) == true { isOver = true }
    }

    // MARK: Tags

    private struct Tag {
        var name: String
        var attributes: [String: [UInt8]]
        var end: Int
    }

    /// What only has text in it, where a "<" starts nothing. Drawings have titles of their own, and what is in a template or
    /// for browsers without scripts is not what the page says.
    private static let opaque: Set<String> = ["script", "style", "title", "textarea", "template", "svg", "iframe", "noembed", "noframes", "xmp"]

    /// Where the tag that ends this one starts, or right here when it has nothing to skip.
    private func content(of name: String, from start: Int, isWhole: Bool) -> Int? {
        guard Self.opaque.contains(name) else { return start }
        var index = start
        while let found = next(UInt8(ascii: "<"), from: index) {
            if found + 1 < bytes.count, bytes[found + 1] == UInt8(ascii: "/"), self.name(at: found + 2) == name {
                // The name may go on in what did not arrive.
                return isWhole || found + 2 + name.utf8.count < bytes.count ? found : nil
            }
            index = found + 1
        }
        // A title that nobody closed is the rest of the page. It is better to go on.
        return isWhole ? (name == "title" ? min(start + 300, bytes.count) : bytes.count) : nil
    }

    private func name(at start: Int) -> String {
        String(decoding: bytes[min(start, bytes.count)...].prefix(40).prefix { $0.isAlphanumeric || $0 == UInt8(ascii: "-") }, as: UTF8.self).lowercased()
    }

    /// `nil` when it does not end here.
    private func tag(at start: Int) -> Tag? {
        let name = name(at: start + 1), limit = min(bytes.count, start + Self.longestTag)
        // Only these say something with what is in them, and a page has thousands of the others.
        let isRead = ["meta", "link", "base"].contains(name)
        var index = start + 1 + name.utf8.count, attributes: [String: [UInt8]] = [:]
        while index < limit {
            let byte = bytes[index]
            if byte == UInt8(ascii: ">") { return Tag(name: name, attributes: attributes, end: index + 1) }
            if byte.isBlank || byte == UInt8(ascii: "/") {
                index += 1
                continue
            }
            let nameStart = index
            index += 1
            while index < limit, !bytes[index].isBlank, !"=/>".utf8.contains(bytes[index]) { index += 1 }
            let key = nameStart..<index
            while index < limit, bytes[index].isBlank { index += 1 }
            guard index < limit else { return nil }
            var value: ArraySlice<UInt8> = []
            if bytes[index] == UInt8(ascii: "=") {
                index += 1
                while index < limit, bytes[index].isBlank { index += 1 }
                guard index < limit else { return nil }
                let quote = bytes[index]
                if quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'") {
                    guard let end = next(quote, from: index + 1), end < limit else { return nil }
                    value = bytes[(index + 1)..<end]
                    index = end + 1
                } else {
                    let end = bytes[index..<limit].firstIndex { $0.isBlank || $0 == UInt8(ascii: ">") } ?? limit
                    value = bytes[index..<end]
                    index = end
                }
            }
            if isRead {
                let key = String(decoding: bytes[key], as: UTF8.self).lowercased()
                if attributes[key] == nil { attributes[key] = Array(value) }
            }
        }
        return nil
    }

    private mutating func read(_ tag: Tag) {
        func text(_ name: String) -> String? { tag.attributes[name].map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } }
        switch tag.name {
        case "meta":
            if charset == nil {
                charset = text("charset") ?? (text("http-equiv") == "content-type" ? text("content").flatMap(Self.charset) : nil)
            }
            guard let content = tag.attributes["content"], content.contains(where: { !$0.isBlank }) else { return }
            // Both are used for both, whatever the protocol says.
            for name in Set([text("property"), text("name")].compactMap(\.self).map(Self.unclosed)) where Self.wanted.contains(name) && meta[name] == nil {
                meta[name] = content
            }
        case "link":
            guard let rel = text("rel"), let address = tag.attributes["href"] else { return }
            for name in rel.split(whereSeparator: \.isWhitespace).map(String.init) where ["canonical", "image_src"].contains(name) && links[name] == nil {
                links[name] = address
            }
        case "base": if base == nil { base = tag.attributes["href"] }
        case "body", "frameset": endHead()
        default: break
        }
    }

    /// Without quotes the end of the tag is a part of the last name in it.
    private static func unclosed(_ name: String) -> String { name.hasSuffix("/") ? String(name.dropLast()) : name }

    private static let wanted: Set<String> = [
        "og:title", "og:description", "og:site_name", "og:url", "og:image", "og:image:url", "og:image:secure_url", "twitter:title", "twitter:description",
        "twitter:image", "twitter:image:src", "description", "application-name",
    ]

    /// Of "text/html; charset=…", in the answer of the site or in the page.
    static func charset(in type: String) -> String? {
        guard let found = type.range(of: "charset=", options: .caseInsensitive) else { return nil }
        let name = type[found.upperBound...].drop { "\"' ".contains($0) }.prefix { !"\"' ;,".contains($0) }
        return name.isEmpty ? nil : name.lowercased()
    }

    // MARK: Bytes

    private func next(_ byte: UInt8, from start: Int) -> Int? {
        guard start < bytes.count else { return nil }
        return bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress, let found = memchr(base + start, Int32(byte), buffer.count - start) else { return nil }
            return UnsafeRawPointer(found) - base
        }
    }

    private func after(_ byte: UInt8, from start: Int, _ isWhole: Bool) -> Int? {
        next(byte, from: start).map { $0 + 1 } ?? (isWhole ? bytes.count : nil)
    }
}
