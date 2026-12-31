import NocthlyDesign
import SwiftUI

// Separate views, so that scrolling redraws them and not what is around them.

/// Text melts at the edges it scrolls under, and a light crosses the part that is being worked on.
struct EditorTextMask: View {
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
        .mask {
            if let marking = model.marking, marking.mark == .working {
                EditorWorkingLight(rects: marking.rects).transition(.opacity)
            } else {
                Color.black.transition(.opacity)
            }
        }
        .nAnimation(.control, value: model.marking?.mark == .working)
    }
}

private struct EditorWorkingLight: View {
    let rects: [CGRect]?

    var body: some View {
        if let rects {
            ZStack {
                Rows(rects: rects, isInverted: true).fill(.black, style: FillStyle(eoFill: true))
                Rows(rects: rects).fill(.black).nShimmer()
            }
        } else {
            Color.black.nShimmer()
        }
    }
}

/// A soft wash over what was just changed, until the person keeps it or takes it back.
struct EditorMarkLayer: View {
    let model: EditorModel

    var body: some View {
        ZStack {
            if let marking = model.marking, marking.mark == .changed, let rects = marking.rects {
                Rows(rects: rects, padding: 3).fill(NTheme.accent.opacity(0.14)).transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .nAnimation(.control, value: model.marking?.mark)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct Rows: Shape {
    var rects: [CGRect]
    var padding: CGFloat = 0
    /// Everything around the rows, with the even-odd rule.
    var isInverted = false
    private nonisolated static let radius: CGFloat = 4

    nonisolated func path(in bounds: CGRect) -> Path {
        var path = Path()
        if isInverted { path.addRect(bounds) }
        for rect in padding > 0 ? TextRows.joined(rects, overlap: Self.radius) : rects {
            let rect = rect.insetBy(dx: -padding, dy: 0).intersection(bounds)
            guard !rect.isNull, !rect.isEmpty else { continue }
            if padding > 0 {
                path.addRoundedRect(in: rect, cornerSize: CGSize(width: Self.radius, height: Self.radius), style: .continuous)
            } else {
                path.addRect(rect)
            }
        }
        return path
    }
}

/// The tick of a task draws itself over its ring.
struct EditorTickLayer: View {
    let model: EditorModel

    var body: some View {
        if let tick = model.tick {
            EditorTickDrawing(moment: tick.moment)
                .frame(width: tick.frame.width, height: tick.frame.height)
                .offset(x: tick.frame.minX, y: tick.frame.minY)
                .id(tick.number)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct EditorTickDrawing: View {
    let moment: Double?
    @State private var progress = 0.0

    var body: some View {
        let progress = moment ?? progress
        Circle()
            .fill(EditorFragment.doneColor.color)
            // The disc is full at half the way, and the tick starts a little before that.
            .scaleEffect(min(progress * 2, 1))
            .overlay {
                TickLine().trim(from: 0, to: min(max((progress - 0.35) / 0.65, 0), 1))
                    .stroke(NTheme.panel, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .padding(EditorFragment.tickInset)
            }
            .onAppear {
                withAnimation(.easeOut(duration: 0.34)) { self.progress = 1 }
            }
    }
}

/// The proportions of `NCheckmark`, which the fragment also draws.
private struct TickLine: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.16, y: rect.minY + rect.height * 0.54))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.4, y: rect.minY + rect.height * 0.77))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.86, y: rect.minY + rect.height * 0.25))
        return path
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
