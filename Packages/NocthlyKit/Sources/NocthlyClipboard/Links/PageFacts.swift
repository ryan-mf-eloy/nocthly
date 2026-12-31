import Foundation
import NocthlyCore

/// What is worth showing of a page: Open Graph first, then what X asks for, then what every page has.
struct PageFacts: Hashable, Sendable {
    var title: String?
    var summary: String?
    var siteName: String?
    /// In the order to try them.
    var pictures: [LinkAddress] = []

    static let longestTitle = 300
    static let longestSummary = 500

    init() {}

    /// - Parameters:
    ///   - asked: the address the person copied.
    ///   - address: the one that answered.
    ///   - charset: what the site says the page is written in.
    init(_ head: PageHead, asked: LinkAddress, address: LinkAddress, charset: String?) {
        let charset = charset ?? head.charset
        func text(_ names: [String], limit: Int) -> String? {
            names.lazy.compactMap { PageText.clean(head.meta[$0].flatMap { PageText.string($0, charset: charset) }, limit: limit) }.first
        }
        let name = text(["og:site_name", "application-name"], limit: 80), names = Self.names(of: address, name)
        let written = text(["og:title", "twitter:title"], limit: Self.longestTitle)
            ?? PageText.clean(head.title.flatMap { PageText.string($0, charset: charset) }, limit: Self.longestTitle)

        func resolved(_ bytes: [UInt8]?, from base: URL) -> URL? {
            bytes.flatMap { PageText.string($0, charset: charset) }.flatMap { LinkAddress.resolving(HTMLEntities.decoded(HTMLEntities.decoded($0)), from: base) }
        }
        let base = resolved(head.base, from: address.url) ?? address.url
        let own = resolved(head.meta["og:url"] ?? head.links["canonical"], from: base)

        // A page for who is not signed in, or of a program that only writes the real one afterwards: it says what the site is,
        // and the link says more than that.
        if asked.path.count > 1, let written, Self.isGeneric(written, names, isRoot: own.map { $0.path.count <= 1 && $0.query == nil } ?? false) { return }

        siteName = name
        title = written.map { Self.without(names, in: $0) }
        summary = text(["og:description", "twitter:description", "description"], limit: Self.longestSummary)
        if summary == title || summary == written { summary = nil }
        let candidates = [
            head.meta["og:image:secure_url"], head.meta["og:image"], head.meta["og:image:url"], head.meta["twitter:image"], head.meta["twitter:image:src"],
            head.links["image_src"],
        ]
        for picture in candidates {
            guard let found = resolved(picture, from: base).flatMap({ LinkAddress(picture: $0.absoluteString) }), !pictures.contains(found) else { continue }
            pictures.append(found)
        }
        pictures = Array(pictures.prefix(2))
    }

    // MARK: Titles

    /// What the site is called: by itself, and by its address.
    private static func names(of address: LinkAddress, _ name: String?) -> Set<String> {
        let labels = address.host.split(separator: ".").dropLast().filter { !["www", "com", "co", "org", "net", "gov", "edu"].contains($0) }
        return Set((labels.map(String.init) + [name, address.host].compactMap(\.self)).map(plain)).subtracting([""])
    }

    private static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
    }

    private static let separators = [" | ", " - ", " – ", " — ", " · ", " • ", " :: ", " » "]

    private static func isGeneric(_ title: String, _ names: Set<String>, isRoot: Bool) -> Bool {
        if names.contains(plain(title)) { return true }
        guard isRoot else { return false }
        return separators.contains { separator in title.components(separatedBy: separator).count > 1 && title.components(separatedBy: separator).first.map { names.contains(plain($0)) } == true }
    }

    /// "Pão de fermentação | Exemplo" says twice where it is: the site is right above it.
    private static func without(_ names: Set<String>, in title: String) -> String {
        for separator in separators {
            guard let found = title.range(of: separator, options: .backwards), names.contains(plain(String(title[found.upperBound...]))) else { continue }
            let rest = title[..<found.lowerBound].trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty { return rest }
        }
        return title
    }
}
