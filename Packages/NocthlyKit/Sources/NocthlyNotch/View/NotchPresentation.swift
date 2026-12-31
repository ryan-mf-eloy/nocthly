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
    /// The height the open screen asked for, or `nil` for the usual one.
    private(set) var panelHeight: CGFloat?
    /// Which way the last change of screen went along the navigation bar: 1 to the right, -1 to the left.
    private(set) var direction: CGFloat = 0
    /// Nothing moves. While disguised, this swaps the background for plain black, blur included.
    private(set) var isSettled = true
    /// Identity of the drawing. A new value replaces it whole, along with any animation in progress.
    private(set) var stage = 0

    /// How far each screen is from its place, sideways, while the fingers hold it. The one that leaves keeps its own.
    private var slides: [NotchContentKey: CGFloat] = [:]
    /// How far the fingers pushed the bottom of the panel up.
    private(set) var lift: CGFloat = 0

    /// The closed notch in the fingers of the person.
    struct Pull: Equatable {
        /// How far its bottom is below its place, which is this far from the top of the screen.
        var drop: CGFloat
        var place: CGFloat
        /// Letting go now opens the panel.
        var isEnough: Bool
    }

    private(set) var pull: Pull?
    @ObservationIgnored private(set) var isSwollen = false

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
    func show(_ phase: NotchPhase, panelHeight: CGFloat? = nil) -> TimeInterval {
        let target = NotchMetrics(phase: phase, notch: notchSize, isPhysical: hasPhysicalNotch, panelHeight: panelHeight)
        guard let motion = NotchMotion.between(self.phase, phase, reducesMotion: reducesMotion) else {
            self.phase = phase
            return target == metrics ? 0 : fit(panelHeight)
        }
        let direction = NotchMotion.direction(from: self.phase, to: phase)
        slides[phase.contentKey] = nil
        // Everything in one transaction: a change outside of it would be drawn first, without the spring.
        withAnimation(motion.animation) {
            isSettled = false
            // Without springs the old and the new drawing crossfade, so nothing travels.
            if motion == .fade { stage += 1 }
            self.direction = direction
            self.phase = phase
            self.panelHeight = panelHeight
            lift = 0
            pull = nil
            metrics = target
        }
        isSwollen = false
        return motion.settleTime
    }

    // MARK: Fingers

    func slide(of key: NotchContentKey) -> CGFloat { slides[key] ?? 0 }

    /// The open screen goes where the fingers are, at once.
    func slide(to offset: CGFloat) { slides[phase.contentKey] = offset }

    func lift(to distance: CGFloat) {
        lift = distance
        metrics = restingMetrics
        metrics.height = max(metrics.height - distance, notchSize.height)
    }

    /// The closed notch comes down with the fingers, at once.
    func pull(by distance: CGFloat, isEnough: Bool) {
        var transaction = Transaction()
        // The spring that comes next, to open or to go back, starts with the speed the fingers had.
        transaction.tracksVelocity = true
        withTransaction(transaction) {
            pull = Pull(drop: distance, place: restingMetrics.height, isEnough: isEnough)
            metrics = restingMetrics.dropped(by: distance)
        }
        isSwollen = false
    }

    /// The closed notch grows a little, or goes back: the sign that it can be pulled.
    func swell(_ isSwollen: Bool) {
        guard isSwollen != self.isSwollen else { return }
        self.isSwollen = isSwollen
        withAnimation(.spring(response: isSwollen ? 0.24 : 0.42, dampingFraction: 0.72)) {
            metrics = isSwollen ? restingMetrics.swollen : restingMetrics
        }
    }

    /// The fingers left, and what they held goes back to its place.
    /// - Returns: how long the movement takes to end.
    func letGo() -> TimeInterval {
        let motion: NotchMotion = reducesMotion ? .fade : .fit
        withAnimation(motion.animation) {
            slides[phase.contentKey] = 0
            lift = 0
            pull = nil
            metrics = restingMetrics
        }
        return motion.settleTime
    }

    private var restingMetrics: NotchMetrics {
        NotchMetrics(phase: phase, notch: notchSize, isPhysical: hasPhysicalNotch, panelHeight: panelHeight)
    }

    /// The open screen grows or shrinks. Its content is laid out in the new height at once and the shape follows.
    /// - Returns: how long the movement takes to end.
    func fit(_ panelHeight: CGFloat?) -> TimeInterval {
        let target = NotchMetrics(phase: phase, notch: notchSize, isPhysical: hasPhysicalNotch, panelHeight: panelHeight)
        let motion: NotchMotion = reducesMotion ? .fade : .fit
        withAnimation(motion.animation) {
            isSettled = false
            self.panelHeight = panelHeight
            metrics = target
        }
        return motion.settleTime
    }

    func settle() { isSettled = true }

    /// Jumps to a phase. Whatever was moving is gone in the same frame.
    /// - Parameter panelHeight: the height the open screen asked for. It asks once, so it would not ask again.
    func cut(to phase: NotchPhase, panelHeight: CGFloat? = nil) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            stage += 1
            self.phase = phase
            self.panelHeight = panelHeight
            slides = [:]
            lift = 0
            pull = nil
            metrics = restingMetrics
            isSettled = true
        }
        isSwollen = false
    }

    /// The screen under the notch changed.
    func place(notchSize: CGSize, hasPhysicalNotch: Bool) {
        self.notchSize = notchSize
        self.hasPhysicalNotch = hasPhysicalNotch
        metrics = NotchMetrics(phase: phase, notch: notchSize, isPhysical: hasPhysicalNotch, panelHeight: panelHeight)
    }
}

extension NotchMotion {
    var animation: Animation {
        guard let spring else { return .easeInOut(duration: Self.fadeDuration) }
        return .spring(response: spring.response, dampingFraction: spring.damping)
    }
}
