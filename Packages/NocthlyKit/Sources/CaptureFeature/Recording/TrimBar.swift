import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Frames of the video with a grip at each end. What is outside the grips is left out of the cut.
struct TrimBar: View {
    let model: RecordingDetailModel
    /// The end being moved, whose time shows above it.
    @State private var moving: Bool?
    private static let height: CGFloat = 44
    private static let grip: CGFloat = 12

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width - Self.grip * 2)
            let start = model.trim.x(of: model.trim.start, width: width)
            let end = model.trim.x(of: model.trim.end, width: width)
            ZStack(alignment: .topLeading) {
                strip(width: width).offset(x: Self.grip)
                shade(from: 0, to: start).offset(x: Self.grip)
                shade(from: end, to: width).offset(x: Self.grip)
                frame(width: end - start).offset(x: start)
                playhead.offset(x: Self.grip + model.trim.x(of: model.position, width: width) - 1)
                handle(isStart: true, x: start, width: width)
                handle(isStart: false, x: end + Self.grip, width: width)
                if let moving { bubble(at: moving ? start + Self.grip / 2 : end + Self.grip * 1.5, isStart: moving) }
                if let progress = model.progress { written(progress, from: start, width: end - start) }
            }
            .coordinateSpace(.named(Self.space))
            .nAnimation(.press, value: moving)
        }
        .frame(height: Self.height)
    }

    private func bubble(at x: CGFloat, isStart: Bool) -> some View {
        Text(CaptureText.preciseDuration(isStart ? model.trim.start : model.trim.end))
            .font(NTheme.Fonts.number(11)).foregroundStyle(NTheme.textPrimary)
            .padding(.horizontal, NTheme.Space.s)
            .frame(height: 22)
            .floatingSurface(cornerRadius: 11)
            .fixedSize()
            .frame(width: 0)
            .offset(x: x, y: -28)
            .allowsHitTesting(false)
            .transition(.opacity)
            .accessibilityHidden(true)
    }

    /// How much of the cut is in its file.
    private func written(_ progress: Double, from start: CGFloat, width: CGFloat) -> some View {
        Capsule().fill(NTheme.textPrimary)
            .frame(width: max(2, width * progress), height: 2)
            .offset(x: start + Self.grip, y: Self.height + 4)
            .nAnimation(.control, value: progress)
            .accessibilityHidden(true)
    }

    private static let space = "trim"

    private func strip(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(model.frames.enumerated()), id: \.offset) { _, image in
                Image(decorative: image, scale: 2)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: width / CGFloat(max(1, model.frames.count)), height: Self.height)
                    .clipped()
            }
        }
        .frame(width: width, height: Self.height)
        .background(NTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    model.pause()
                    model.seek(to: model.trim.time(at: drag.location.x, width: width), isPrecise: false)
                }
                .onEnded { drag in model.seek(to: model.trim.time(at: drag.location.x, width: width)) }
        )
        .accessibilityElement()
        .accessibilityLabel(L("Posição", "Position"))
        .accessibilityValue(CaptureText.spokenDuration(model.position))
        .accessibilityAdjustableAction { model.seek(to: model.position + ($0 == .increment ? 1 : -1)) }
    }

    private func shade(from start: CGFloat, to end: CGFloat) -> some View {
        Rectangle().fill(NTheme.panel.opacity(0.7)).frame(width: max(0, end - start), height: Self.height)
            .offset(x: start).allowsHitTesting(false)
    }

    private func frame(width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous)
            .strokeBorder(NTheme.textPrimary.opacity(model.trim.isTrimmed ? 1 : 0.5), lineWidth: 2)
            .frame(width: max(0, width) + Self.grip * 2, height: Self.height)
            .allowsHitTesting(false)
    }

    private var playhead: some View {
        Capsule().fill(NTheme.textPrimary).frame(width: 2, height: Self.height + 8).offset(y: -4)
            .shadow(color: .black.opacity(0.6), radius: 2)
            .allowsHitTesting(false)
    }

    private func handle(isStart: Bool, x: CGFloat, width: CGFloat) -> some View {
        let isActive = model.trim.isTrimmed
        return UnevenRoundedRectangle(
            topLeadingRadius: isStart ? NTheme.Radius.small : 0, bottomLeadingRadius: isStart ? NTheme.Radius.small : 0,
            bottomTrailingRadius: isStart ? 0 : NTheme.Radius.small, topTrailingRadius: isStart ? 0 : NTheme.Radius.small, style: .continuous
        )
            .fill(NTheme.textPrimary.opacity(isActive || moving == isStart ? 1 : 0.5))
            .overlay { Capsule().fill(NTheme.textOnLight.opacity(0.6)).frame(width: 2, height: 14) }
            .frame(width: Self.grip, height: Self.height)
            // Easier to grab than it looks.
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
            .offset(x: x - 8)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged {
                        moving = isStart
                        move(isStart, to: $0.location.x, width: width, isPrecise: false)
                    }
                    .onEnded {
                        moving = nil
                        move(isStart, to: $0.location.x, width: width, isPrecise: true)
                    }
            )
            .accessibilityElement()
            .accessibilityLabel(isStart ? L("Início do corte", "Start of the cut") : L("Fim do corte", "End of the cut"))
            .accessibilityValue(CaptureText.spokenDuration(isStart ? model.trim.start : model.trim.end))
            .accessibilityAdjustableAction { direction in
                let step: TimeInterval = direction == .increment ? 0.5 : -0.5
                if isStart {
                    model.moveStart(to: model.trim.start + step, isPrecise: true)
                } else {
                    model.moveEnd(to: model.trim.end + step, isPrecise: true)
                }
            }
    }

    private func move(_ isStart: Bool, to x: CGFloat, width: CGFloat, isPrecise: Bool) {
        let time = model.trim.time(at: x - Self.grip, width: width)
        if isStart { model.moveStart(to: time, isPrecise: isPrecise) } else { model.moveEnd(to: time, isPrecise: isPrecise) }
    }
}
