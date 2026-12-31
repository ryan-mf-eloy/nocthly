import CoreGraphics

/// Decides when the conversation scrolls by itself: only while the person is at the end.
nonisolated struct ScrollFollow: Equatable, Sendable {
    struct Position: Equatable, Sendable {
        var offset: CGFloat
        var content: CGFloat
        var container: CGFloat

        fileprivate var end: CGFloat { max(content - container, 0) }
        /// Bouncing past the end is not scrolling back.
        fileprivate var settled: CGFloat { min(offset, end) }
        var distanceToEnd: CGFloat { end - settled }
    }

    /// Close enough to the end to follow again.
    static let reach: CGFloat = 24

    private(set) var isFollowing = true
    private var last: Position?

    /// Returns whether the view should go to the end.
    mutating func update(_ new: Position) -> Bool {
        defer { last = new }
        guard let last else { return isFollowing && new.distanceToEnd > 1 }
        let layoutMoved = new.content < last.content || new.container != last.container
        if new.settled < last.settled - 1, !layoutMoved {
            isFollowing = false
        } else if new.distanceToEnd <= Self.reach {
            isFollowing = true
        }
        return isFollowing && new.distanceToEnd > 1 && (new.content != last.content || new.container != last.container)
    }

    /// The person asked to go to the end, or sent something.
    mutating func jump() { isFollowing = true }
}
