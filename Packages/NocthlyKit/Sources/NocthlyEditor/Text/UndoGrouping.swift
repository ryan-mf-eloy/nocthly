import Foundation

/// Decides where one step of undo ends and the next begins while someone types.
nonisolated struct UndoGrouping: Hashable, Sendable {
    /// A pause this long starts a new step.
    static let pause: TimeInterval = 1.2
    /// After this many characters a step ends at the next space.
    static let length = 40

    private var lastTime: TimeInterval = -.infinity
    private var typed = 0

    /// - Returns: true when what is about to be typed belongs to a new step.
    mutating func startsNewStep(typing text: String, at time: TimeInterval) -> Bool {
        defer { lastTime = time }
        let isBreak = text.contains(where: \.isNewline)
        let isLong = typed >= Self.length && text.first?.isWhitespace == true
        guard time - lastTime > Self.pause || isBreak || isLong else {
            typed += text.count
            return false
        }
        typed = text.count
        return true
    }

    /// The next character starts a step, whatever it is.
    mutating func reset() { lastTime = -.infinity }
}
