import NocthlyDesign
import SwiftUI

/// One track giving way to another: in the direction it was asked for, or one through the other when they have nothing to
/// do with each other.
private struct TrackStep: ViewModifier {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    let way: TrackWay
    /// 1 waits at the side it comes from, -1 has gone to the other one, 0 is in place.
    let side: CGFloat
    /// How far it goes. `nil` for text and other things that fade on the way.
    let width: CGFloat?

    func body(content: Content) -> some View {
        let slides = way.step != 0 && !reduceMotion
        content
            .opacity(side == 0 || (slides && width != nil) ? 1 : 0)
            .offset(x: slides ? side * way.step * (width ?? 22) : 0)
            .scaleEffect(slides || reduceMotion || width == nil || side == 0 ? 1 : 1.05)
    }
}

extension AnyTransition {
    static func track(_ way: TrackWay, width: CGFloat? = nil) -> AnyTransition {
        .asymmetric(
            insertion: .modifier(active: TrackStep(way: way, side: 1, width: width), identity: TrackStep(way: way, side: 0, width: width)),
            removal: .modifier(active: TrackStep(way: way, side: -1, width: width), identity: TrackStep(way: way, side: 0, width: width))
        )
    }
}

extension View {
    /// The spring of a change of track: heavier than the one of a page, because a cover is a thing.
    func trackAnimation(value: some Equatable) -> some View { modifier(TrackAnimation(value: value)) }
}

private struct TrackAnimation<Value: Equatable>: ViewModifier {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    let value: Value

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? NMotion.fade : .spring(response: 0.5, dampingFraction: 0.86), value: value)
    }
}
