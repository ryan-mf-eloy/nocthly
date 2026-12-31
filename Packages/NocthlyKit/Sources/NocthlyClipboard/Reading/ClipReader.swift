import Foundation
import NocthlyCore

/// What was read from the clipboard, still as the app that copied it wrote it.
struct RawCopy: Sendable {
    struct Item: Sendable {
        var data: [String: Data] = [:]
    }

    /// What a person would say it is, from the types alone.
    enum Subject: Sendable { case files, image, other }

    var subject: Subject
    var items: [Item]
    var color: PasteColor?

    var isEmpty: Bool { items.allSatisfy(\.data.isEmpty) && color == nil }
    /// An empty text and nothing else is how some apps empty the clipboard.
    var isEmptyText: Bool { !items.isEmpty && items.allSatisfy { $0.data.count == 1 && $0.data[PasteType.text]?.isEmpty == true } }
}

/// Turns what is on the clipboard into something for the history.
enum ClipReader {
    enum Limit {
        static let image = 20 * 1_024 * 1_024
        static let text = 5 * 1_024 * 1_024
        /// Without it the text is still there.
        static let formatting = 5 * 1_024 * 1_024
        static let items = 500
        /// Of what is shown and searched. What is pasted has everything.
        static let shownCharacters = 100_000
        static let titleCharacters = 300
        /// A bigger one is written as a PNG, which takes a fraction of it.
        static let looseImage = 1_024 * 1_024
    }

    // MARK: On the main thread

    /// Reads only what will be kept, since an app may have to draw what it promised. `nil` when there are too many things.
    @MainActor
    static func read(_ pasteboard: any Pasteboard) -> RawCopy? {
        let items = pasteboard.items
        guard items.count <= Limit.items else { return nil }
        let types = items.map { Set($0.types) }

        func collect(_ subject: RawCopy.Subject, _ wanted: (Set<String>) -> [String]) -> RawCopy {
            var copy = RawCopy(subject: subject, items: [])
            for (item, types) in zip(items, types) {
                var raw = RawCopy.Item()
                for type in wanted(types) where types.contains(type) { raw.data[type] = item.data(for: type) }
                copy.items.append(raw)
            }
            return copy
        }

        let hasPicture = types.contains { !$0.isDisjoint(with: PasteType.pictures) || $0.contains(PasteType.pdf) }
        if types.contains(where: { $0.contains(PasteType.file) }) {
            let copy = collect(.files) { $0.contains(PasteType.file) ? [PasteType.file, PasteType.text] : [] }
            // An app that lends a file with the image it copied takes the file away later. The Finder sends an icon with every
            // file, but not as one of these.
            let isLent = types.allSatisfy { !$0.isDisjoint(with: [PasteType.png, PasteType.jpeg, PasteType.gif]) }
                && copy.items.allSatisfy { $0.data[PasteType.file].flatMap(fileURL).map(isPassing) ?? true }
            if !isLent { return copy }
        }
        if hasPicture {
            let words = collect(.other) { _ in [PasteType.text] }
            // Spreadsheets and slides send a drawing of the text too.
            if !words.items.contains(where: { saysSomething($0.data[PasteType.text]) }) {
                var copy = collect(.image) { types in
                    let picture = PasteType.pictures.first(where: types.contains)
                    return [picture, PasteType.pdf, PasteType.html, PasteType.url].compactMap { $0 }
                }
                for index in copy.items.indices { copy.items[index].data.merge(words.items[index].data) { image, _ in image } }
                return copy
            }
        }
        var copy = collect(.other) { _ in [PasteType.text, PasteType.html, PasteType.rtf, PasteType.url, PasteType.urlName, PasteType.color] }
        if types.contains(where: { $0.contains(PasteType.color) }) { copy.color = pasteboard.color }
        return copy
    }

    /// Whether there is something here that can be kept, before reading any of it.
    static func canKeep(_ types: some Sequence<String>) -> Bool { types.contains(where: PasteType.kept.contains) }

    /// Text that is more than the address of the image it came with.
    private static func saysSomething(_ data: Data?) -> Bool {
        guard let data else { return false }
        let text = string(data).trimmingCharacters(in: .whitespacesAndNewlines.union(["\u{fffc}"]))
        return !text.isEmpty && address(in: text) == nil
    }

    private static func isPassing(_ url: URL) -> Bool {
        let path = url.path
        return ["/var/folders/", "/tmp/", "/Library/Caches/", ".photoslibrary/"].contains(where: path.contains)
    }

    // MARK: Anywhere else

    struct Result: Sendable {
        var clip: Clip
        var payload: ClipPayload
        /// Everything it says, for the guard. `clip.text` may be shorter.
        var words: String
    }

    enum Outcome: Sendable {
        case kept(Result)
        case tooLarge
        /// There is nothing in it for a person.
        case nothing
    }

    /// - Parameter compress: writes a TIFF as a PNG. `nil` when it cannot.
    static func clip(
        from copy: RawCopy, source: Clip.Source?, at date: Date, compress: @Sendable (Data) -> Data? = { _ in nil }
    ) -> Outcome {
        let outcome: Outcome = switch copy.subject {
        case .files: files(copy)
        case .image: image(copy, compress)
        case .other: other(copy)
        }
        guard case .kept(var result) = outcome else { return outcome }
        result.clip.source = source
        result.clip.copiedAt = date
        result.clip.byteCount = result.payload.byteCount
        return .kept(result)
    }

    private static func payload(_ items: [RawCopy.Item], richestFirst types: [String]) -> ClipPayload {
        ClipPayload(items: items.compactMap { item in
            let kept = types.compactMap { type in
                item.data[type].flatMap { $0.isEmpty ? nil : ClipPayload.Representation(type: type, data: $0) }
            }
            return kept.isEmpty ? nil : ClipPayload.Item(representations: kept)
        })
    }

    // MARK: Files and images

    private static func files(_ copy: RawCopy) -> Outcome {
        let items = copy.items.filter { $0.data[PasteType.file].flatMap(fileURL) != nil }
        let paths = items.compactMap { $0.data[PasteType.file].flatMap(fileURL)?.path }
        guard !paths.isEmpty else { return .nothing }
        let text = paths.joined(separator: "\n")
        return .kept(Result(clip: Clip(kind: .files, text: text), payload: payload(items, richestFirst: [PasteType.file, PasteType.text]), words: ""))
    }

    private static func image(_ copy: RawCopy, _ compress: (Data) -> Data?) -> Outcome {
        var items = copy.items
        for index in items.indices {
            guard let loose = items[index].data[PasteType.tiff], loose.count > Limit.looseImage, let small = compress(loose), small.count < loose.count else {
                continue
            }
            items[index].data[PasteType.tiff] = nil
            items[index].data[PasteType.png] = small
        }
        let pictures = PasteType.pictures + [PasteType.pdf]
        items.removeAll { item in pictures.allSatisfy { item.data[$0]?.isEmpty ?? true } }
        guard let first = items.first, let picture = pictures.lazy.compactMap({ first.data[$0] }).first else { return .nothing }
        var payload = payload(items, richestFirst: pictures + [PasteType.html, PasteType.url, PasteType.text])
        if payload.byteCount > Limit.image {
            // The drawing without pixels can be what is heavy.
            for index in items.indices where items[index].data.count > 1 { items[index].data[PasteType.pdf] = nil }
            payload = Self.payload(items, richestFirst: pictures + [PasteType.html, PasteType.url, PasteType.text])
            guard payload.byteCount <= Limit.image, !payload.items.isEmpty else { return .tooLarge }
        }
        let size = ImageHeader.size(of: picture)
        return .kept(Result(clip: Clip(kind: .image, pixelWidth: size?.width, pixelHeight: size?.height), payload: payload, words: ""))
    }

    // MARK: Text, links and colours

    private static func other(_ copy: RawCopy) -> Outcome {
        var items = copy.items
        for index in items.indices {
            for type in [PasteType.html, PasteType.rtf] where (items[index].data[type]?.count ?? 0) > Limit.formatting { items[index].data[type] = nil }
        }
        let glances = items.map { Glance($0) }
        let text = glances.compactMap(\.text).joined(separator: "\n")
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= Limit.text else { return .tooLarge }

        if let color = copy.color?.hex, trimmed.isEmpty || self.color(in: trimmed) != nil {
            return .kept(Result(clip: Clip(kind: .color, text: color), payload: payload(items, richestFirst: [PasteType.color, PasteType.text]), words: ""))
        }
        if glances.count == 1, let glance = glances.first, let link = glance.link {
            let payload = payload(items, richestFirst: [PasteType.url, PasteType.urlName, PasteType.html, PasteType.rtf, PasteType.text])
            let clip = Clip(kind: .link, text: link.address, title: link.title, hasFormatting: link.isNamedInFormatting)
            return .kept(Result(clip: clip, payload: payload, words: [link.address, link.title].compactMap { $0 }.joined(separator: "\n")))
        }
        guard !trimmed.isEmpty else { return .nothing }
        let payload = payload(items, richestFirst: [PasteType.rtf, PasteType.html, PasteType.text])
        if let color = self.color(in: trimmed) { return .kept(Result(clip: Clip(kind: .color, text: color), payload: payload, words: "")) }
        let clip = Clip(kind: .text, text: String(text.prefix(Limit.shownCharacters)), hasFormatting: glances.contains(where: \.isFormatted))
        return .kept(Result(clip: clip, payload: payload, words: text))
    }

    /// One item that is text, with what its formatting adds.
    private struct Glance {
        struct Link {
            var address: String
            var title: String?
            /// Pasted with its formatting, the title takes the place of the address.
            var isNamedInFormatting: Bool
        }

        private(set) var text: String?
        private(set) var isFormatted = false
        private(set) var link: Link?

        init(_ item: RawCopy.Item) {
            let html = item.data[PasteType.html].map { HTMLGlance(string($0)) }, rtf = item.data[PasteType.rtf].map(RTFGlance.init)
            let plain = item.data[PasteType.text].map(string), url = item.data[PasteType.url].flatMap(ClipReader.url)
            let name = item.data[PasteType.urlName].map(string)?.trimmingCharacters(in: .whitespacesAndNewlines)
            text = plain ?? html?.text.trimmingCharacters(in: .newlines) ?? rtf?.text.trimmingCharacters(in: .newlines) ?? url
            isFormatted = html?.isFormatted == true || rtf?.isFormatted == true
            if let plain, let html, !isFormatted { isFormatted = Self.letters(plain) != Self.letters(html.text) }

            guard let written = text?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            // Some apps write the title where the others write the address.
            let address = ClipReader.address(in: written) ?? (written.isEmpty || written == name ? url.flatMap(ClipReader.address) : nil)
            guard let address else { return }
            let words = html?.linkText.flatMap { $0.isEmpty || ClipReader.address(in: $0) != nil ? nil : $0 }
            let title = [name, words].compactMap { $0 }.first { !$0.isEmpty && $0 != address && ClipReader.address(in: $0) == nil }
            link = Link(address: address, title: title.map { String($0.prefix(Limit.titleCharacters)) }, isNamedInFormatting: words != nil)
        }

        private static func letters(_ text: String) -> String { String(text.filter { !$0.isWhitespace }) }
    }

    // MARK: Pieces

    static func string(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }

    /// The address when the text is one of the web and nothing else.
    static func address(in text: String) -> String? {
        let start = text.prefix(8).lowercased()
        guard start.hasPrefix("https://") || start.hasPrefix("http://"), text.utf8.count <= 8_192, !text.contains(where: \.isWhitespace),
              let host = URL(string: text)?.host, !host.isEmpty
        else { return nil }
        return text
    }

    /// "#RRGGBB" for `#RGB` and `#RRGGBB`. "#482" is the number of something far more often than a colour, "#333" is not.
    static func color(in text: String) -> String? {
        guard text.first == "#" else { return nil }
        let digits = text.dropFirst().uppercased()
        guard digits.utf8.allSatisfy(\.isHex) else { return nil }
        switch digits.utf8.count {
        case 6: return "#" + digits
        case 3 where !digits.utf8.allSatisfy(\.isDigit) || Set(digits).count == 1: return "#" + digits.map { "\($0)\($0)" }.joined()
        default: return nil
        }
    }

    /// Written as text by nearly everybody, and as a property list by some.
    private static func url(_ data: Data) -> String? {
        guard data.starts(with: Data("bplist".utf8)) else { return string(data).trimmingCharacters(in: .whitespacesAndNewlines) }
        let decoder = PropertyListDecoder()
        return (try? decoder.decode([String].self, from: data))?.first
    }

    private static func fileURL(_ data: Data) -> URL? {
        guard let text = url(data), let url = URL(string: text), url.isFileURL else { return nil }
        return url
    }
}
