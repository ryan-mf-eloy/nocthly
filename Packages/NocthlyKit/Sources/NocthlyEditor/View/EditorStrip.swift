import NocthlyDesign
import SwiftUI

/// Puts one view over a place in the text: above it when there is room, otherwise below, and always in sight. Fills
/// the editor, so it goes over it as an overlay.
///
///     MarkdownEditor(…).overlay { NextToText(controller.markFrame) { strip } }
public struct NextToText: Layout {
    private let anchor: CGRect?

    /// - Parameter anchor: from the top left corner of the editor. `nil` is the whole text, with its strip at the bottom.
    public init(_ anchor: CGRect?) { self.anchor = anchor }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let room = ProposedViewSize(bounds.size)
        for subview in subviews {
            let origin = StripPlacement.origin(of: subview.sizeThatFits(room), anchor: anchor, in: bounds.size)
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), anchor: .topLeading, proposal: room)
        }
    }
}

/// The surface of the strips over the text. Clicks on it do not ask for the keyboard: what is typed stays where it was.
struct EditorStripSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(NTheme.Space.xs)
            .floatingSurface()
            .keyboardZone(false)
    }
}

extension View {
    /// Dresses what goes in `NextToText`.
    public func editorStrip() -> some View { modifier(EditorStripSurface()) }
}
