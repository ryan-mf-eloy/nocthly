import NocthlyDesign
import SwiftUI

// Separate views, so that scrolling redraws them and not what is around them.

/// Text melts at the edges it scrolls under.
struct EditorEdgeMask: View {
    let model: EditorModel
    private static let length: CGFloat = 20

    var body: some View {
        let extent = model.extent
        let edge = extent.container > 0 ? min(Self.length / extent.container, 0.5) : 0
        LinearGradient(
            stops: [
                .init(color: .black.opacity(1 - extent.topFade(length: Self.length)), location: 0),
                .init(color: .black, location: edge),
                .init(color: .black, location: 1 - edge),
                .init(color: .black.opacity(1 - extent.bottomFade(length: Self.length)), location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
    }
}

/// A thin indicator that shows while the text moves.
struct EditorScrollThumb: View {
    let model: EditorModel
    @State private var isVisible = false

    var body: some View {
        let thumb = model.extent.thumb
        Capsule()
            .fill(NTheme.textPrimary.opacity(0.32))
            .frame(width: 3, height: thumb?.length ?? 0)
            .offset(x: -2, y: thumb?.position ?? 0)
            .opacity(isVisible && thumb != nil ? 1 : 0)
            .animation(NMotion.fade, value: isVisible)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: model.extent.offset) {
                // The first time is only the text appearing.
                guard model.extent.offset > 0 || isVisible else { return }
                isVisible = true
                try? await Task.sleep(for: .milliseconds(800))
                if !Task.isCancelled { isVisible = false }
            }
    }
}
