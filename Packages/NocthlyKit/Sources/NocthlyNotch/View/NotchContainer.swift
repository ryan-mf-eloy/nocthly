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

    /// A phase at rest, for previews and snapshots.
    public init(phase: NotchPhase, notchSize: CGSize, hasPhysicalNotch: Bool, slots: NotchSlots) {
        self.init(
            presentation: NotchPresentation(phase: phase, notchSize: notchSize, hasPhysicalNotch: hasPhysicalNotch),
            slots: slots
        )
    }

    public var body: some View {
        // The outgoing drawing keeps the values it had while it leaves, so they are passed, not observed.
        ZStack(alignment: .top) {
            NotchStage(
                phase: presentation.phase,
                metrics: presentation.metrics,
                notchSize: presentation.notchSize,
                hasPhysicalNotch: presentation.hasPhysicalNotch,
                isSettled: presentation.isSettled,
                slots: slots,
                onNavigationSize: { [presentation] in presentation.navigationSize = $0 }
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
    let phase: NotchPhase
    let metrics: NotchMetrics
    let notchSize: CGSize
    let hasPhysicalNotch: Bool
    let isSettled: Bool
    let slots: NotchSlots
    let onNavigationSize: (CGSize) -> Void

    private var size: CGSize { NotchLayout.size(for: phase, notch: notchSize) }

    var body: some View {
        ZStack(alignment: .top) {
            NotchSurface(
                metrics: metrics, phase: phase, notchSize: notchSize, hasPhysicalNotch: hasPhysicalNotch,
                background: phase == .disguised && isSettled ? nil : slots.background
            )
            content
                .frame(width: NotchLayout.canvas.width, height: NotchLayout.canvas.height, alignment: .top)
                .clipShape(NotchSilhouette(metrics: metrics))
            navigation
        }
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
                        .frame(width: notchSize.width, height: notchSize.height)
                    slots.compactTrailing(activity)
                        .frame(width: NotchLayout.compactEarWidth, height: notchSize.height)
                }
                .transition(.notchContent)
                .id(phase.contentKey)
            case .peek(let peek):
                slots.peek(peek)
                    .frame(width: size.width, height: max(0, size.height - notchSize.height))
                    .padding(.top, notchSize.height)
                    .transition(.notchContent)
                    .id(phase.contentKey)
            case .expanded(let route):
                slots.expanded(route)
                    .frame(width: size.width, height: size.height)
                    .transition(.notchContent)
                    .id(phase.contentKey)
            }
        }
    }

    private var navigation: some View {
        ZStack(alignment: .top) {
            if phase.hasNavigation, case .expanded(let route) = phase {
                slots.navigation(route)
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { onNavigationSize($0) }
                    .transition(.notchContent)
            }
        }
        .offset(y: metrics.height + NotchHitRegion.navigationGap)
    }
}

/// Background of the shape. SwiftUI calls it once per frame with the interpolated size.
private struct NotchSurface: View, Animatable {
    var metrics: NotchMetrics
    let phase: NotchPhase
    let notchSize: CGSize
    let hasPhysicalNotch: Bool
    /// `nil` draws plain black: a closed notch has no blur to pay for.
    let background: ((NotchBackdrop) -> AnyView)?

    nonisolated var animatableData: NotchMetrics.Vector {
        get { metrics.vector }
        set { metrics.vector = newValue }
    }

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
private struct NotchSilhouette: Shape {
    private var width: CGFloat
    private var height: CGFloat
    private var outline: NotchShape

    init(metrics: NotchMetrics) {
        width = metrics.width
        height = metrics.height
        outline = NotchShape(topRadius: metrics.topRadius, bottomRadius: metrics.bottomRadius)
    }

    nonisolated var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, NotchShape.AnimatableData> {
        get { AnimatablePair(AnimatablePair(width, height), outline.animatableData) }
        set {
            width = newValue.first.first
            height = newValue.first.second
            outline.animatableData = newValue.second
        }
    }

    nonisolated func path(in rect: CGRect) -> Path {
        let width = max(0, width)
        return outline.path(in: CGRect(x: rect.midX - width / 2, y: rect.minY, width: width, height: max(0, height)))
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

private struct NotchContentFade: ViewModifier {
    /// 0 = out, 1 = in place.
    let presence: CGFloat

    func body(content: Content) -> some View {
        content
            .opacity(presence)
            .blur(radius: 8 * (1 - presence))
            .scaleEffect(0.97 + 0.03 * presence, anchor: .top)
    }
}

extension AnyTransition {
    /// Comes in after the shape and is gone before it.
    fileprivate static var notchContent: AnyTransition {
        let fade = AnyTransition.modifier(active: NotchContentFade(presence: 0), identity: NotchContentFade(presence: 1))
        return .asymmetric(
            insertion: fade.animation(.easeOut(duration: 0.26).delay(NotchMotion.contentDelay)),
            removal: fade.animation(.easeOut(duration: NotchMotion.contentExit))
        )
    }
}
