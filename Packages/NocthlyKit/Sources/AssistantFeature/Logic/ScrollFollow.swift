import CoreGraphics

/// Decides when the conversation scrolls by itself: while the person is at the end, and to keep their place when
/// older turns appear above it.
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

    enum Move: Equatable, Sendable {
        case end
        case offset(CGFloat)
    }

    /// Close enough to the end to follow again.
    static let reach: CGFloat = 24

    private(set) var isFollowing = true
    private var last: Position?
    private var isRevealing = false

    /// Returns where the view should go.
    mutating func update(_ new: Position) -> Move? {
        defer { last = new }
        guard let last else { return isFollowing && new.distanceToEnd > 1 ? .end : nil }
        if isRevealing, new.content > last.content {
            isRevealing = false
            if !isFollowing, abs(new.offset - last.offset) < 1 { return .offset(new.offset + new.content - last.content) }
        }
        let layoutMoved = new.content < last.content || new.container != last.container
        if new.settled < last.settled - 1, !layoutMoved {
            isFollowing = false
        } else if new.distanceToEnd <= Self.reach {
            isFollowing = true
        }
        let sizeChanged = new.content != last.content || new.container != last.container
        return isFollowing && new.distanceToEnd > 1 && sizeChanged ? .end : nil
    }

    /// Older turns are about to be added above.
    mutating func reveal() { isRevealing = true }

    /// The person asked to go to the end, or sent something.
    mutating func jump() { isFollowing = true }
}
