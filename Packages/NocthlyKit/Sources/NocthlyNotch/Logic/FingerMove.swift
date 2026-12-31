import CoreGraphics
import Foundation

/// One event of a trackpad or of a wheel, in the words of the gestures.
nonisolated struct FingerMove: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        /// Two fingers rest on the trackpad and may start.
        case resting
        case began, moved, ended, cancelled
        /// The fingers have left, and the trackpad goes on by itself for a while.
        case inertia
        /// The wheel of a mouse, which tells neither when it starts nor when it stops.
        case wheel
    }

    var phase: Phase
    /// How far the fingers went since the last event, right and down when positive.
    var x: CGFloat
    var y: CGFloat
    /// In points. The steps of a wheel are in lines, and say little about how far it turned.
    var isPrecise: Bool
    var time: TimeInterval

    /// - Parameters:
    ///   - deltaX: as the system gives it, already turned around for those who chose natural scrolling.
    ///   - isInverted: whether it was turned around. The fingers do the same with either choice.
    init(phase: Phase, deltaX: CGFloat, deltaY: CGFloat, isInverted: Bool, isPrecise: Bool, time: TimeInterval) {
        let sign: CGFloat = isInverted ? 1 : -1
        self.phase = phase
        x = sign * deltaX
        y = sign * deltaY
        self.isPrecise = isPrecise
        self.time = time
    }
}
