import Foundation

/// The other ways people call the user in a meeting.
nonisolated struct AliasList: Equatable, Sendable {
    static let limit = 12
    static let longest = 40

    private(set) var names: [String]

    init(_ names: [String] = []) { self.names = names }

    var isFull: Bool { names.count >= Self.limit }

    /// Takes one name, or several separated by commas. Repeated ones are left out, whatever the accents and case.
    /// - Parameter name: the person's main name, which does not need to be here.
    /// - Returns: whether anything was added.
    @discardableResult
    mutating func add(_ text: String, besides name: String = "") -> Bool {
        var known = Set((names + [name]).map(Self.fold))
        let count = names.count
        for part in text.split(whereSeparator: { ",;\n".contains($0) }) {
            let alias = String(Self.tidy(String(part)).prefix(Self.longest))
            guard !isFull, !alias.isEmpty, known.insert(Self.fold(alias)).inserted else { continue }
            names.append(alias)
        }
        return names.count > count
    }

    mutating func remove(_ name: String) { names.removeAll { $0 == name } }

    @discardableResult
    mutating func removeLast() -> String? { names.popLast() }

    private static func tidy(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func fold(_ text: String) -> String {
        tidy(text).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
