import CoreGraphics
import Foundation

/// Two fingers, or the wheel of a mouse, over the closed notch. Down brings the panel, and nothing else does anything.
///
/// Pure, like `PanelSwipe`, which knows how far is enough.
nonisolated struct NotchPull: Equatable, Sendable {
    enum Answer: Equatable, Sendable {
        case nothing
        /// The bottom of the notch is this far below its place.
        /// - Parameter ticks: it has just become enough to open.
        case drop(CGFloat, isEnough: Bool, ticks: Bool)
        case open
        /// The fingers left too early, and what they held goes back.
        case letGo
    }

    /// Steps of a wheel, one soon after the other, that are clearly meant: one or two happen by accident.
    static let turns: CGFloat = 3
    static let pause: TimeInterval = 0.5
    /// Points of a wheel without steps that count as one.
    static let turn: CGFloat = 20

    private var swipe: PanelSwipe?
    private var turned: CGFloat = 0
    private var lastTurn: TimeInterval?

    /// The fingers are on it since they started, whether or not it is already clear where they go.
    var isHeld: Bool { swipe != nil }

    mutating func take(_ move: FingerMove) -> Answer {
        switch move.phase {
        case .resting, .inertia: return .nothing
        case .wheel: return turn(move)
        case .began: self = NotchPull(swipe: PanelSwipe(ground: .closed))
        case .moved, .ended, .cancelled: break
        }
        guard var swipe else { return .nothing }
        let wasLow = swipe.isLow
        switch swipe.move(x: move.x, y: move.y, at: move.time) {
        case .drop(let distance):
            guard move.phase == .ended || move.phase == .cancelled else {
                self.swipe = swipe
                return .drop(distance, isEnough: swipe.isLow, ticks: swipe.isLow && !wasLow)
            }
            self = NotchPull()
            return move.phase == .ended && swipe.goal == .open ? .open : .letGo
        case .wait where move.phase == .began || move.phase == .moved:
            self.swipe = swipe
            return .nothing
        case .wait, .leave, .slide, .lift:
            self = NotchPull()
            return .nothing
        }
    }

    init() {}

    private init(swipe: PanelSwipe) { self.swipe = swipe }

    private mutating func turn(_ move: FingerMove) -> Answer {
        let isSoon = lastTurn.map { move.time - $0 <= Self.pause } ?? false
        let before = isSoon ? turned : 0
        self = NotchPull()
        guard move.y > 0, move.y > abs(move.x) else { return .nothing }
        turned = before + (move.isPrecise ? min(move.y / Self.turn, 1) : 1)
        lastTurn = move.time
        guard turned >= Self.turns else { return .nothing }
        self = NotchPull()
        return .open
    }
}
