import Foundation

/// An address of the web that may be opened without anybody clicking on it. It is taken apart here and put together again
/// from what was looked at, so that the request cannot understand it in another way.
///
/// Always over https: macOS lets no app use anything else with a site, and the certificate is what makes sure that the
/// answer comes from the place that has the name (see `HostLookup`).
struct LinkAddress: Hashable, Sendable {
    let host: String
    /// As it is asked for: without the part after "#", and without what only says where the link was clicked.
    let url: URL
    fileprivate(set) var path: String
    fileprivate(set) var query: String?
    fileprivate(set) var fragment: String?

    /// Long enough for the address of a page. What is longer carries something.
    static let longest = 2_048

    /// A page: public, and without anything in it that opens a door. `nil` in doubt.
    init?(page text: String) {
        guard let parsed = Self(parsing: text), !LinkSecrets.arePresent(in: parsed) else { return nil }
        self = parsed.withoutTrackers
    }

    /// The picture of a page. The site chose its address, which says nothing about the person.
    init?(picture text: String) { self.init(parsing: text) }

    private init?(parsing text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= Self.longest, !text.utf8.contains(where: { $0 <= 0x20 || $0 == 0x7F || $0 == UInt8(ascii: "\\") }) else { return nil }
        let start = text.prefix(8).lowercased(), port: Substring
        var rest: Substring
        if start == "https://" {
            (rest, port) = (text.dropFirst(8), "443")
        } else if start.hasPrefix("http://") {
            (rest, port) = (text.dropFirst(7), "80")
        } else {
            return nil
        }
        let authority = rest.prefix { !"/?#".contains($0) }
        rest = rest[authority.endIndex...]
        let parts = authority.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard let name = parts.first.map(String.init), parts.count == 1 || parts[1].isEmpty || parts[1] == port, let host = Self.host(name) else { return nil }
        self.init(host: host, rest: rest)
    }

    private init?(host: String, rest: Substring) {
        let pieces = rest.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let sent = (pieces.first ?? "").split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let path = Self.escaped(sent.first ?? ""), query = sent.count > 1 ? Self.escaped(sent[1]) : nil
        guard let url = URL(string: "https://\(host)\(path.isEmpty ? "/" : path)\(query.map { "?" + $0 } ?? "")"), url.host == host else { return nil }
        self.host = host
        self.url = url
        self.path = path
        self.query = query
        fragment = pieces.count > 1 ? String(pieces[1]) : nil
    }

    // MARK: The name of the site

    /// A name in the public part of the internet. A number written in any way, a machine of this network and a name that only
    /// exists here are not.
    static func host(_ text: String) -> String? {
        var name = text.lowercased()
        if name.utf8.contains(where: { $0 >= 0x80 }) {
            // "ação.example" goes over the network in another form, and can turn into a number on the way.
            guard let ascii = URL(string: "https://\(name)/")?.host, !ascii.utf8.contains(where: { $0 >= 0x80 }) else { return nil }
            name = ascii.lowercased()
        }
        if name.hasSuffix(".") { name.removeLast() }
        let labels = name.split(separator: ".", omittingEmptySubsequences: false)
        guard name.utf8.count <= 253, labels.count >= 2, let top = labels.last, labels.allSatisfy(isLabel),
              top.utf8.count >= 2, top.utf8.allSatisfy(\.isLetter) || top.hasPrefix("xn--"), !unreachable.contains(String(top))
        else { return nil }
        return name
    }

    private static func isLabel(_ label: Substring) -> Bool {
        (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-"
            && label.utf8.allSatisfy { $0.isAlphanumeric || $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: "_") }
    }

    /// Set aside by the IETF for what is not the internet, or used inside companies and by routers.
    private static let unreachable: Set<String> = [
        "local", "localhost", "localdomain", "internal", "intranet", "private", "lan", "home", "corp", "mail", "arpa", "test", "example", "invalid",
        "onion", "alt",
    ]

    // MARK: Writing it down

    /// Where a page points at, by an address that may only have the part that is different.
    static func resolving(_ reference: String, from base: URL) -> URL? {
        let reference = escaped(reference.trimmingCharacters(in: .whitespacesAndNewlines))
        return reference.isEmpty ? nil : URL(string: reference, relativeTo: base)?.absoluteURL
    }

    /// What an address can have as it is stays, and the rest is written with percent signs.
    private static func escaped(_ text: some StringProtocol) -> String {
        let bytes = Array(text.utf8), digits = Array("0123456789ABCDEF".utf8)
        var result: [UInt8] = []
        for (index, byte) in bytes.enumerated() {
            let isEscape = byte == UInt8(ascii: "%") && index + 2 < bytes.count && bytes[index + 1].isHex && bytes[index + 2].isHex
            if isEscape || byte.isAlphanumeric || "-._~!$&'()*+,;=:@/?#".utf8.contains(byte) {
                result.append(byte)
            } else {
                result += [UInt8(ascii: "%"), digits[Int(byte >> 4)], digits[Int(byte & 15)]]
            }
        }
        return String(decoding: result, as: UTF8.self)
    }

    // MARK: What is not sent

    private var withoutTrackers: LinkAddress {
        guard let query else { return self }
        let kept = LinkSecrets.parameters(in: query).filter { !LinkSecrets.isTracker($0.name) }.map(\.source)
        let rest = LinkSecrets.saysAllInItsPath(self) || kept.isEmpty ? path : path + "?" + kept.joined(separator: "&")
        return LinkAddress(host: host, rest: rest[...]) ?? self
    }
}
