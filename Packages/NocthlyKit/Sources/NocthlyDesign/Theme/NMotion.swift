import SwiftUI

/// The springs of the app. `animation(reduced:)` swaps them for a short fade.
public nonisolated enum NMotion: CaseIterable, Sendable {
    case open, close, route
    /// Compact notch and peeks.
    case compact
    /// Small things inside the panel: selection, toggles, menus.
    case control
    /// One screen giving way to another inside the same tab.
    case page
    /// A button under the pointer.
    case press

    public var response: Double {
        switch self {
        case .open: 0.42
        case .close: 0.34
        case .route: 0.38
        case .compact: 0.40
        case .control: 0.28
        case .page: 0.36
        case .press: 0.18
        }
    }

    public var damping: Double {
        switch self {
        case .open: 0.78
        case .close: 0.92
        case .route: 0.86
        case .compact: 0.74
        case .control: 0.88
        case .page: 0.92
        case .press: 0.9
        }
    }

    public static let reducedDuration: TimeInterval = 0.15
    /// What every spring becomes with reduced motion.
    public static let fade = Animation.easeOut(duration: reducedDuration)
    /// Colour changes on hover and press.
    public static let hover = Animation.easeOut(duration: 0.12)

    public func animation(reduced: Bool = false) -> Animation {
        reduced ? Self.fade : .spring(response: response, dampingFraction: damping)
    }

    /// Content comes in this long after the shape starts to grow.
    public static let contentDelay: TimeInterval = 0.06
    public static let staggerStep: TimeInterval = 0.018
    public static let staggerLimit = 8

    /// Delay of a list item; items past the limit arrive together with the last one.
    public static func staggerDelay(at index: Int) -> TimeInterval {
        Double(min(max(index, 0), staggerLimit)) * staggerStep
    }
}

extension View {
    /// `animation(_:value:)` with a Nocthly spring that respects reduced motion.
    public func nAnimation(_ motion: NMotion, value: some Equatable) -> some View {
        modifier(MotionModifier(motion: motion, value: value))
    }

    /// Brings list items in one after another. Apply it to each item with its position.
    public func staggeredAppear(index: Int) -> some View {
        modifier(StaggeredAppear(index: index))
    }

    /// How panel content comes in and goes: opacity, blur 8 → 0 and scale 0.97 → 1, after the shape.
    public func contentReveal(isVisible: Bool) -> some View {
        modifier(ContentReveal(isVisible: isVisible))
    }
}

private struct MotionModifier<Value: Equatable>: ViewModifier {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    let motion: NMotion
    let value: Value

    func body(content: Content) -> some View {
        content.animation(motion.animation(reduced: reduceMotion), value: value)
    }
}

/// Fades and lifts a list item into place, 18 ms after the one before it.
public struct StaggeredAppear: ViewModifier {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var isShown = false
    private let index: Int

    public init(index: Int) { self.index = index }

    public func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isShown || reduceMotion ? 0 : 6)
            .onAppear {
                let animation = NMotion.route.animation(reduced: reduceMotion)
                withAnimation(reduceMotion ? animation : animation.delay(NMotion.staggerDelay(at: index))) {
                    isShown = true
                }
            }
    }
}

private struct ContentReveal: ViewModifier {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    let isVisible: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .blur(radius: isVisible || reduceMotion ? 0 : 8)
            .scaleEffect(isVisible || reduceMotion ? 1 : 0.97, anchor: .top)
            .animation(animation, value: isVisible)
    }

    private var animation: Animation {
        if reduceMotion { return NMotion.fade }
        return isVisible
            ? NMotion.open.animation().delay(NMotion.contentDelay)
            : .easeOut(duration: 0.12)
    }
}
