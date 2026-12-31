import CoreGraphics
import Foundation

/// Follows the window of System Settings by looking at it, which is the only way without another permission. It looks
/// often only while the window moves.
nonisolated struct GuideTracker: Sendable {
    enum Answer: Equatable, Sendable {
        /// The window blinks out while its pages change. That is no reason to move.
        case stay
        case hide
        case stand(beside: CGRect)
    }

    static let patience: TimeInterval = 0.4
    static let calm: TimeInterval = 0.25
    static let moving: TimeInterval = 1.0 / 60

    private var window: CGRect?
    private var lostAt: TimeInterval?
    private var movedAt = -TimeInterval.infinity
    private var lastLook: TimeInterval?
    /// How long the person has been looking at the card.
    private(set) var shown: TimeInterval = 0
    private(set) var isShowing = false

    /// - Parameters:
    ///   - window: `nil` when it is not there, or another app is in front.
    ///   - isPrivate: a password or Touch ID is being asked for. Nothing may stand beside that.
    mutating func look(at window: CGRect?, isPrivate: Bool, now: TimeInterval) -> Answer {
        if isShowing, let lastLook { shown += min(now - lastLook, 1) }
        lastLook = now
        if isPrivate { return hide() }
        guard let window else {
            guard let lostAt else {
                self.lostAt = now
                return isShowing ? .stay : .hide
            }
            return isShowing && now - lostAt < Self.patience ? .stay : hide()
        }
        lostAt = nil
        if let known = self.window, known != window { movedAt = now }
        self.window = window
        isShowing = true
        return .stand(beside: window)
    }

    /// How long to wait before the next look.
    func pause(isDragging: Bool, now: TimeInterval) -> TimeInterval {
        isShowing && (isDragging || now - movedAt < Self.patience) ? Self.moving : Self.calm
    }

    private mutating func hide() -> Answer {
        isShowing = false
        return .hide
    }
}

/// What to add when the switch is still off after a while.
nonisolated enum GuideHint: Hashable, Sendable {
    case none
    /// The app is not in the list.
    case add
    /// It is there and on, left by another copy of the app, and does nothing.
    case renew

    static func after(_ shown: TimeInterval) -> GuideHint {
        switch shown {
        case ..<12: .none
        case ..<32: .add
        default: .renew
        }
    }
}
