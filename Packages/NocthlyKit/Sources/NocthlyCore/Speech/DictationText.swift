import Foundation

/// What is being said, inside what was already in the field.
public struct DictationText: Hashable, Sendable {
    /// What the field had before, to put back.
    public let original: String
    private let before: String
    private let after: String
    private var settled = ""
    private var volatile = ""

    /// - Parameter caret: where the words go, in UTF-16 units. `nil` is the end.
    public init(field: String, caret: Int? = nil) {
        original = field
        let index = caret.flatMap { Range(NSRange(location: $0, length: 0), in: field)?.lowerBound } ?? field.endIndex
        before = String(field[..<index])
        after = String(field[index...])
    }

    public mutating func hear(settled: String, volatile: String) {
        self.settled = settled.trimmingCharacters(in: .whitespacesAndNewlines)
        self.volatile = volatile.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether anything was said.
    public var isEmpty: Bool { settled.isEmpty && volatile.isEmpty }

    /// The whole field.
    public var text: String { start + volatile + rest }

    /// The words that may still change, in UTF-16 units of `text`. `nil` when there are none.
    public var volatileRange: NSRange? {
        volatile.isEmpty ? nil : NSRange(location: start.utf16.count, length: volatile.utf16.count)
    }

    /// Right after the last word said.
    public var caret: Int { (start + volatile).utf16.count }

    /// Up to the words that may still change.
    private var start: String {
        guard !isEmpty else { return before }
        return before + (Self.touches(before.last) ? " " : "") + settled + (settled.isEmpty || volatile.isEmpty ? "" : " ")
    }

    private var rest: String {
        guard !isEmpty, let next = after.first else { return after }
        return next.isLetter || next.isNumber ? " " + after : after
    }

    /// Whether a word needs a space after it.
    private static func touches(_ last: Character?) -> Bool {
        guard let last else { return false }
        return !last.isWhitespace && !"([{\"“‘«¿¡/@#".contains(last)
    }
}

/// What was said since the microphone opened.
public struct SpokenText: Hashable, Sendable {
    public private(set) var settled = ""
    public private(set) var volatile = ""

    public init() {}

    public mutating func hear(_ event: TranscriptEvent) {
        let text = event.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if event.isFinal {
            settled = Self.joined(settled, text)
            volatile = ""
        } else {
            volatile = text
        }
    }

    /// Nothing changes any more.
    public mutating func settle() {
        settled = Self.joined(settled, volatile)
        volatile = ""
    }

    private static func joined(_ first: String, _ second: String) -> String {
        first.isEmpty || second.isEmpty ? first + second : first + " " + second
    }
}

/// When a dictation ends by itself: whoever stopped speaking may have forgotten the microphone.
public struct DictationPatience: Sendable {
    /// Quiet after the last words.
    public static let afterWords: TimeInterval = 6
    /// Quiet when nothing was said at all.
    public static let beforeWords: TimeInterval = 12

    private var hasWords = false
    private var quietSince: TimeInterval?

    public init() {}

    /// The microphone opened, or what was said changed.
    public mutating func hear(at time: TimeInterval, isText: Bool) {
        hasWords = hasWords || isText
        quietSince = max(quietSince ?? time, time)
    }

    /// Never before the microphone opened: the download of a language may take longer.
    public func isOver(at time: TimeInterval) -> Bool {
        guard let quietSince else { return false }
        return time - quietSince >= (hasWords ? Self.afterWords : Self.beforeWords)
    }
}
