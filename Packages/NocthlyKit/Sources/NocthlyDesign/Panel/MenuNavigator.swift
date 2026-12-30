import Foundation

/// Which menu entry is highlighted, and how the keyboard moves it. No views, so it is easy to test.
nonisolated struct MenuNavigator: Hashable, Sendable {
    struct Entry: Hashable, Sendable {
        var title: String
        /// False for separators, headers and disabled items.
        var isSelectable: Bool
    }

    enum Move: Hashable, Sendable { case up, down, first, last }

    private(set) var entries: [Entry]
    private(set) var highlighted: Int?
    private var typed = ""
    private var typedAt: TimeInterval = -.infinity

    /// Letters typed further apart than this start a new search.
    static let typingWindow: TimeInterval = 1

    init(entries: [Entry], highlighted: Int? = nil) {
        self.entries = entries
        self.highlighted = highlighted.flatMap { entries.indices.contains($0) && entries[$0].isSelectable ? $0 : nil }
    }

    mutating func move(_ move: Move) {
        let enabled = entries.map(\.isSelectable)
        let next = switch move {
        case .up: SelectionMath.next(from: highlighted, by: -1, enabled: enabled, wraps: true)
        case .down: SelectionMath.next(from: highlighted, by: 1, enabled: enabled, wraps: true)
        case .first: enabled.firstIndex(of: true)
        case .last: enabled.lastIndex(of: true)
        }
        if let next { highlighted = next }
    }

    mutating func hover(_ index: Int?) {
        if let index {
            guard entries.indices.contains(index), entries[index].isSelectable else { return }
        }
        highlighted = index
    }

    /// Jumps to the entry that starts with what was typed. Repeating one letter cycles through its matches.
    /// - Returns: false when the text is not something to search for.
    mutating func type(_ text: String, at time: TimeInterval) -> Bool {
        guard !text.isEmpty, text.allSatisfy({ $0.isLetter || $0.isNumber || ($0 == " " && !typed.isEmpty) }) else { return false }
        if time - typedAt > Self.typingWindow { typed = "" }
        typedAt = time
        let isCycling = typed.count == 1 && Self.fold(typed) == Self.fold(text)
        if !isCycling { typed += text }
        let query = Self.fold(typed)
        let matches = entries.indices.filter { entries[$0].isSelectable && Self.fold(entries[$0].title).hasPrefix(query) }
        if isCycling || typed.count == 1, let current = highlighted {
            highlighted = matches.first { $0 > current } ?? matches.first ?? current
        } else {
            highlighted = matches.first ?? highlighted
        }
        return true
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
