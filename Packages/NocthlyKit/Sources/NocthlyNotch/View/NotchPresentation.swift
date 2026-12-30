import NocthlyCore
import Observation
import SwiftUI

/// What the container draws. It trails the model on purpose: only the window layer decides when and how a
/// new phase is shown.
@Observable
final class NotchPresentation {
    private(set) var phase: NotchPhase = .disguised
    private(set) var metrics: NotchMetrics
    private(set) var notchSize: CGSize
    private(set) var hasPhysicalNotch: Bool
    /// Nothing moves. While disguised, this swaps the background for plain black, blur included.
    private(set) var isSettled = true
    /// Identity of the drawing. A new value replaces it whole, along with any animation in progress.
    private(set) var stage = 0

    @ObservationIgnored var reducesMotion = false
    /// Size of the navigation pill, measured by the container.
    @ObservationIgnored var navigationSize: CGSize = .zero {
        didSet { if navigationSize != oldValue { onNavigationResize?() } }
    }
    @ObservationIgnored var onNavigationResize: (() -> Void)?
    /// Called when Esc reached the outermost view without being used.
    @ObservationIgnored var onUnusedEscape: (() -> Void)?

    init(
        phase: NotchPhase = .disguised, notchSize: CGSize = CGSize(width: 190, height: 32), hasPhysicalNotch: Bool = false
    ) {
        self.phase = phase
        self.notchSize = notchSize
        self.hasPhysicalNotch = hasPhysicalNotch
        metrics = NotchMetrics(phase: phase, notch: notchSize, isPhysical: hasPhysicalNotch)
    }

    /// Moves to a phase from wherever the shape is now.
    /// - Returns: how long the movement takes to end.
    func show(_ phase: NotchPhase) -> TimeInterval {
        let target = NotchMetrics(phase: phase, notch: notchSize, isPhysical: hasPhysicalNotch)
        guard let motion = NotchMotion.between(self.phase, phase, reducesMotion: reducesMotion) else {
            self.phase = phase
            metrics = target
            return 0
        }
        isSettled = false
        withAnimation(motion.animation) {
            // Without springs the old and the new drawing crossfade, so nothing travels.
            if motion == .fade { stage += 1 }
            self.phase = phase
            metrics = target
        }
        return motion.settleTime
    }

    func settle() { isSettled = true }

    /// Jumps to a phase. Whatever was moving is gone in the same frame.
    func cut(to phase: NotchPhase) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            stage += 1
            self.phase = phase
            metrics = NotchMetrics(phase: phase, notch: notchSize, isPhysical: hasPhysicalNotch)
            isSettled = true
        }
    }

    /// The screen under the notch changed.
    func place(notchSize: CGSize, hasPhysicalNotch: Bool) {
        self.notchSize = notchSize
        self.hasPhysicalNotch = hasPhysicalNotch
        metrics = NotchMetrics(phase: phase, notch: notchSize, isPhysical: hasPhysicalNotch)
    }
}

extension NotchMotion {
    var animation: Animation {
        guard let spring else { return .easeInOut(duration: Self.fadeDuration) }
        return .spring(response: spring.response, dampingFraction: spring.damping)
    }
}
