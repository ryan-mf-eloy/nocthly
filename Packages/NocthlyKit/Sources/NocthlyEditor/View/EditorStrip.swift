import NocthlyDesign
import SwiftUI

/// Puts one view next to a place in the text: on one side of it, on the other without room there, and always in sight. Fills
/// the editor, so it goes over it as an overlay.
///
///     MarkdownEditor(…).overlay { NextToText(controller.markFrame) { strip } }
public struct NextToText: Layout {
    private let anchor: CGRect?
    private let prefersBelow: Bool

    /// - Parameters:
    ///   - anchor: from the top left corner of the editor. `nil` is the whole text, with its strip at the bottom.
    ///   - prefersBelow: under the place, and over it only without room. For what stays there until the person decides.
    public init(_ anchor: CGRect?, prefersBelow: Bool = false) {
        self.anchor = anchor
        self.prefersBelow = prefersBelow
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let room = ProposedViewSize(bounds.size)
        for subview in subviews {
            let origin = StripPlacement.origin(of: subview.sizeThatFits(room), anchor: anchor, in: bounds.size, prefersBelow: prefersBelow)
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
