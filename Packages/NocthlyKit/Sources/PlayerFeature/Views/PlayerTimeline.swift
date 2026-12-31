import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Where it is. The bar grows under the pointer, says the time of the point below it, and is dragged.
struct PlayerTimeline: View {
    let model: PlayerModel
    let playing: NowPlaying
    let duration: TimeInterval
    @Environment(\.displayScale) private var displayScale
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    /// From the left of the bar.
    @State private var pointer: CGFloat?
    /// A fraction of the whole, while it is dragged.
    @State private var drag: Double?

    private static let height: CGFloat = 16

    init(model: PlayerModel, playing: NowPlaying, duration: TimeInterval) {
        self.model = model
        self.playing = playing
        self.duration = duration
        _drag = State(initialValue: model.fixedDrag)
    }

    var body: some View {
        TimelineView(Beats(beat: drag == nil && model.fixedNow == nil ? PlayerBeat(playing, pixels: width * displayScale) : nil)) { context in
            let position = drag.map { $0 * duration } ?? playing.position(at: model.fixedNow ?? context.date)
            VStack(spacing: 3) {
                bar(position)
                times(position)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(L("Posição", "Position"))
        .accessibilityValue(spoken)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: model.skip(PlayerKey.seconds)
            case .decrement: model.skip(-PlayerKey.seconds)
            @unknown default: break
            }
        }
    }

    private var canSeek: Bool { model.accepts(.seek) }

    private var spoken: String {
        let position = PlayerTime.spoken(playing.position(at: model.now)), whole = PlayerTime.spoken(duration)
        return L("\(position) de \(whole)", "\(position) of \(whole)")
    }

    private func bar(_ position: TimeInterval) -> some View {
        let done = width * min(max(position / duration, 0), 1)
        let isTouched = drag != nil || pointer != nil
        return ZStack(alignment: .leading) {
            Rectangle().fill(NTheme.textPrimary.opacity(0.2))
            if let pointer, drag == nil { Rectangle().fill(NTheme.textPrimary.opacity(0.18)).frame(width: pointer).transition(.opacity) }
            Rectangle().fill(NTheme.textPrimary).frame(width: done)
        }
        .frame(height: drag != nil ? 10 : isTouched ? 7 : 4)
        .clipShape(Capsule())
        .frame(height: Self.height)
        .overlay(alignment: .topLeading) { bubble }
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onContinuousHover { phase in
            guard canSeek else { return }
            switch phase {
            case .active(let place): pointer = min(max(place.x, 0), width)
            case .ended: pointer = nil
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag = fraction(at: $0.location.x) }
                .onEnded {
                    model.seek(to: fraction(at: $0.location.x) * duration)
                    drag = nil
                },
            isEnabled: canSeek
        )
        .animation(reduceMotion ? NMotion.fade : .spring(response: 0.26, dampingFraction: 0.68), value: isTouched)
        .animation(reduceMotion ? NMotion.fade : .spring(response: 0.26, dampingFraction: 0.68), value: drag == nil)
    }

    private func fraction(at x: CGFloat) -> Double { width > 0 ? min(max(x / width, 0), 1) : 0 }

    /// The time of the point below the pointer, just above it.
    @ViewBuilder private var bubble: some View {
        if let place = drag.map({ $0 * width }) ?? pointer, width > 0 {
            Text(PlayerTime.label(place / width * duration))
                .font(NTheme.Fonts.number(11, weight: .semibold))
                .foregroundStyle(NTheme.textPrimary)
                .fixedSize()
                .frame(width: 60)
                .offset(x: min(max(place, 14), width - 14) - 30, y: -13)
                .transition(.opacity.combined(with: .offset(y: 4)))
                .allowsHitTesting(false)
        }
    }

    private func times(_ position: TimeInterval) -> some View {
        HStack {
            Text(PlayerTime.label(position)).foregroundStyle(drag == nil ? NTheme.textSecondary : NTheme.textPrimary)
            Spacer(minLength: 0)
            Text(PlayerTime.remaining(at: position, of: duration)).foregroundStyle(NTheme.textSecondary)
        }
        .font(NTheme.Fonts.number(11))
    }
}

/// The beats of `PlayerBeat` for SwiftUI. Without one it draws once and rests.
private nonisolated struct Beats: TimelineSchedule {
    let beat: PlayerBeat?

    func entries(from startDate: Date, mode: Mode) -> AnySequence<Date> {
        beat.map { AnySequence($0.dates(from: startDate)) } ?? AnySequence([startDate])
    }
}

/// Something without an end has no line to follow, only the sign that it is happening now.
struct LiveLine: View {
    let isPlaying: Bool

    var body: some View {
        HStack(spacing: NTheme.Space.s) {
            NStatusDot(NTheme.accent, isLive: isPlaying, label: L("Ao vivo", "Live"))
            Text(L("Ao vivo", "Live")).nText(.label, NTheme.textPrimary).accessibilityHidden(true)
        }
    }
}
