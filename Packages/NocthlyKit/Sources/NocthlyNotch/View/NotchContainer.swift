import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Draws the notch at the top of a fixed canvas. Only the shape moves; the canvas never changes size.
public struct NotchContainer: View {
    private let presentation: NotchPresentation
    private let slots: NotchSlots

    init(presentation: NotchPresentation, slots: NotchSlots) {
        self.presentation = presentation
        self.slots = slots
    }

    public var body: some View {
        // The outgoing drawing keeps the values it had while it leaves, so they are passed, not observed.
        ZStack(alignment: .top) {
            NotchStage(
                presentation: presentation,
                phase: presentation.phase,
                metrics: presentation.metrics,
                panelHeight: presentation.panelHeight,
                notchSize: presentation.notchSize,
                hasPhysicalNotch: presentation.hasPhysicalNotch,
                isSettled: presentation.isSettled,
                slots: slots
            )
            .transition(.opacity)
            .id(presentation.stage)
        }
        .frame(width: NotchLayout.canvas.width, height: NotchLayout.canvas.height, alignment: .top)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        // Inner views are asked first. SwiftUI does not always tell AppKit that nobody wanted the key.
        .onKeyPress(.escape) {
            presentation.onUnusedEscape?()
            return .handled
        }
        .onExitCommand { presentation.onUnusedEscape?() }
    }
}

private struct NotchStage: View {
    let presentation: NotchPresentation
    let phase: NotchPhase
    let metrics: NotchMetrics
    let panelHeight: CGFloat?
    let notchSize: CGSize
    let hasPhysicalNotch: Bool
    let isSettled: Bool
    let slots: NotchSlots

    private var size: CGSize { NotchLayout.size(for: phase, notch: notchSize, panelHeight: panelHeight) }

    var body: some View {
        MovingShape(
            metrics: metrics, phase: phase, notchSize: notchSize, hasPhysicalNotch: hasPhysicalNotch,
            background: phase == .disguised && isSettled ? nil : slots.background,
            content: content, navigation: navigation
        )
        .frame(width: NotchLayout.canvas.width, height: NotchLayout.canvas.height, alignment: .top)
    }

    /// Laid out in its final size from the start: the shape uncovers it, and nothing reflows on the way.
    private var content: some View {
        ZStack(alignment: .top) {
            switch phase {
            case .disguised:
                EmptyView()
            case .compact(let activity):
                HStack(spacing: 0) {
                    slots.compactLeading(activity)
                        .frame(width: NotchLayout.compactEarWidth, height: notchSize.height)
                    Color.clear
                        .overlay { slots.compactMiddle(activity) }
                        .frame(width: notchSize.width, height: notchSize.height)
                    slots.compactTrailing(activity)
                        .frame(width: NotchLayout.compactEarWidth, height: notchSize.height)
                }
                .transition(.notchContent(presentation))
                .id(phase.contentKey)
            case .peek(let peek):
                slots.peek(peek)
                    .frame(width: size.width, height: max(0, size.height - notchSize.height))
                    .padding(.top, notchSize.height)
                    .transition(.notchContent(presentation))
                    .id(phase.contentKey)
            case .expanded(let route):
                slots.expanded(route)
                    .frame(width: size.width, height: size.height)
                    .modifier(HeldByFingers(presentation: presentation, key: phase.contentKey))
                    .transition(.notchContent(presentation))
                    .id(phase.contentKey)
            }
            PulledFace(presentation: presentation)
        }
    }

    private var navigation: some View {
        ZStack(alignment: .top) {
            if phase.hasNavigation, case .expanded(let route) = phase {
                slots.navigation(route)
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { [presentation] in presentation.navigationSize = $0 }
                    .transition(.notchNavigation)
            }
        }
    }
}

/// The black shape, what is inside it and what hangs below it, all placed from the same interpolated outline. SwiftUI
/// calls it once per frame; the views it receives are already built, so only their place changes.
private struct MovingShape<Content: View, Navigation: View>: View, Animatable {
    var metrics: NotchMetrics
    let phase: NotchPhase
    let notchSize: CGSize
    let hasPhysicalNotch: Bool
    /// `nil` draws plain black: a closed notch has no blur to pay for.
    let background: ((NotchBackdrop) -> AnyView)?
    let content: Content
    let navigation: Navigation

    nonisolated var animatableData: NotchMetrics.Vector {
        get { metrics.vector }
        set { metrics.vector = newValue }
    }

    var body: some View {
        ZStack(alignment: .top) {
            NotchSurface(
                metrics: metrics, phase: phase, notchSize: notchSize, hasPhysicalNotch: hasPhysicalNotch, background: background
            )
            content
                .frame(width: NotchLayout.canvas.width, height: NotchLayout.canvas.height, alignment: .top)
                .clipShape(NotchSilhouette(metrics: metrics))
            navigation
                .offset(y: metrics.height + NotchHitRegion.navigationGap)
        }
    }
}

/// Background of the shape in the size of the current frame.
private struct NotchSurface: View {
    let metrics: NotchMetrics
    let phase: NotchPhase
    let notchSize: CGSize
    let hasPhysicalNotch: Bool
    let background: ((NotchBackdrop) -> AnyView)?

    var body: some View {
        let drawable = metrics.drawable
        ZStack {
            if let background {
                background(NotchBackdrop(
                    phase: phase,
                    size: CGSize(width: drawable.width, height: drawable.height),
                    topRadius: drawable.topRadius,
                    bottomRadius: drawable.bottomRadius,
                    notchSize: notchSize,
                    hasPhysicalNotch: hasPhysicalNotch
                ))
            } else {
                Color.black
            }
        }
        .frame(width: drawable.width, height: drawable.height)
        .clipShape(NotchShape(topRadius: drawable.topRadius, bottomRadius: drawable.bottomRadius))
        .accessibilityHidden(true)
    }
}

/// The shape at the top centre of the canvas, to clip content that is larger than it.
nonisolated private struct NotchSilhouette: Shape {
    let metrics: NotchMetrics

    nonisolated func path(in rect: CGRect) -> Path {
        let drawable = metrics.drawable
        return NotchShape(topRadius: drawable.topRadius, bottomRadius: drawable.bottomRadius).path(
            in: CGRect(x: rect.midX - drawable.width / 2, y: rect.minY, width: drawable.width, height: drawable.height)
        )
    }
}

nonisolated extension NotchMetrics {
    typealias Vector = AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>>

    var vector: Vector {
        get { AnimatablePair(AnimatablePair(width, height), AnimatablePair(topRadius, bottomRadius)) }
        set {
            width = newValue.first.first
            height = newValue.first.second
            topRadius = newValue.second.first
            bottomRadius = newValue.second.second
        }
    }
}

/// Comes out from behind the camera housing while the closed notch is pulled, and wakes up when letting go opens it.
private struct PulledFace: View {
    let presentation: NotchPresentation

    var body: some View {
        if let pull = presentation.pull {
            let presence = min(max((pull.drop - 14) / 26, 0), 1)
            NocthlyFace(mood: pull.isEnough ? .neutral : .sleeping, isActive: false)
                .frame(width: 24, height: 23)
                .foregroundStyle(NTheme.textPrimary)
                .opacity(presence)
                .scaleEffect(0.8 + 0.2 * presence)
                .frame(height: pull.drop)
                .padding(.top, pull.place)
                .transition(.opacity.animation(.easeOut(duration: NotchMotion.contentExit)))
                .accessibilityHidden(true)
        }
    }
}

/// The screen while two fingers move it. Only this is drawn again with each event, not the screen.
private struct HeldByFingers: ViewModifier {
    let presentation: NotchPresentation
    let key: NotchContentKey

    func body(content: Content) -> some View {
        let slide = presentation.slide(of: key), lift = presentation.lift
        content
            .offset(x: slide)
            .opacity(max(1 - abs(slide) / 420 - lift / 240, 0))
    }
}

private struct NotchContentFade: ViewModifier {
    let presentation: NotchPresentation
    /// 0 is in place, 1 has not come yet, -1 has gone.
    let side: CGFloat

    func body(content: Content) -> some View {
        // Read from the presentation and not kept here: the content that leaves was built before the way was known.
        let direction = presentation.direction, distance = abs(side)
        content
            .opacity(1 - distance)
            .blur(radius: 8 * distance)
            .scaleEffect(direction == 0 ? 1 - 0.03 * distance : 1, anchor: .top)
            .offset(x: side * direction * 44)
    }
}

private struct NotchNavigationFade: ViewModifier {
    let presence: CGFloat

    func body(content: Content) -> some View {
        content
            .opacity(presence)
            .scaleEffect(0.9 + 0.1 * presence, anchor: .top)
            .offset(y: -14 * (1 - presence))
    }
}

extension AnyTransition {
    /// Comes in after the shape and is gone before it. Between screens it also slides, the way the bar was followed.
    fileprivate static func notchContent(_ presentation: NotchPresentation) -> AnyTransition {
        func fade(_ side: CGFloat) -> AnyTransition {
            .modifier(
                active: NotchContentFade(presentation: presentation, side: side),
                identity: NotchContentFade(presentation: presentation, side: 0)
            )
        }
        return .asymmetric(
            insertion: fade(1).animation(.spring(response: 0.36, dampingFraction: 0.92).delay(NotchMotion.contentDelay)),
            removal: fade(-1).animation(.easeOut(duration: NotchMotion.contentExit))
        )
    }

    /// Drops out from under the panel.
    fileprivate static var notchNavigation: AnyTransition {
        let fade = AnyTransition.modifier(active: NotchNavigationFade(presence: 0), identity: NotchNavigationFade(presence: 1))
        return .asymmetric(
            insertion: fade.animation(.spring(response: 0.42, dampingFraction: 0.8).delay(NotchMotion.contentDelay * 2)),
            removal: fade.animation(.easeOut(duration: NotchMotion.contentExit))
        )
    }
}
