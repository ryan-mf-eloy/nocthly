import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The buttons that the app accepts now, around play and pause, which never move from the middle.
struct PlayerTransport: View {
    let model: PlayerModel
    let track: PlayingTrack

    private var playing: NowPlaying { track.playing }

    var body: some View {
        let sides = TransportSides(playing, canSkip: model.canSkip)
        HStack(spacing: 0) {
            corner { if let isOn = playing.isShuffled, model.accepts(.shuffle) { shuffle(isOn) } }
            Spacer(minLength: 0)
            HStack(spacing: sides.spacing) {
                if sides.hasTracks { side(sides.previous) { trackButton(-1) } }
                if sides.hasSkips { skipButton(-1) }
                playButton.opacity(model.canToggle ? 1 : 0.35).disabled(!model.canToggle)
                if sides.hasSkips { skipButton(1) }
                if sides.hasTracks { side(sides.next) { trackButton(1) } }
            }
            Spacer(minLength: 0)
            corner { if let mode = playing.repeatMode, model.accepts(.repeats) { repeats(mode) } }
        }
        // The symbols of the corners, not the room around them, end where the timeline does.
        .padding(.horizontal, -TransportSides.cornerMargin)
        .nAnimation(.control, value: sides)
    }

    /// Keeps its place when the app does not accept what goes there.
    @ViewBuilder private func side(_ isShown: Bool, @ViewBuilder button: () -> some View) -> some View {
        if isShown { button() } else { Color.clear.frame(width: TransportSides.button, height: TransportSides.button) }
    }

    private func corner(@ViewBuilder button: () -> some View) -> some View {
        ZStack { button() }.frame(width: TransportSides.corner, height: TransportSides.button)
    }

    private var playButton: some View {
        let isPlaying = playing.isPlaying
        return TouchButton(in: Circle()) { model.toggle() } surface: { touch in
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(NTheme.Fonts.symbol(20, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(NTheme.textOnLight)
                // The triangle looks off to the left when it is measured in the middle.
                .offset(x: isPlaying ? 0 : 1)
                .frame(width: TransportSides.play, height: TransportSides.play)
                .background(NTheme.textPrimary, in: Circle())
                .modifier(GivesWay(touch: touch))
        }
        .nAnimation(.control, value: isPlaying)
        .accessibilityLabel(isPlaying ? L("Pausar", "Pause") : L("Tocar", "Play"))
    }

    private func trackButton(_ step: Int) -> some View {
        TouchButton(in: Circle()) { model.change(by: step) } surface: { touch in
            Image(systemName: step > 0 ? "forward.fill" : "backward.fill")
                .font(NTheme.Fonts.symbol(18, weight: .medium))
                .foregroundStyle(NTheme.textPrimary)
                .modifier(GivesWay(touch: touch, slide: CGFloat(step) * 4))
                .frame(width: TransportSides.button, height: TransportSides.button)
        }
        .accessibilityLabel(step > 0 ? L("Próxima", "Next") : L("Anterior", "Previous"))
    }

    private func skipButton(_ step: Int) -> some View {
        TouchButton(in: Circle()) { model.skip(TimeInterval(step) * PlayerKey.seconds) } surface: { touch in
            Image(systemName: step > 0 ? "goforward.15" : "gobackward.15")
                .font(NTheme.Fonts.symbol(20))
                .foregroundStyle(NTheme.textPrimary)
                .modifier(GivesWay(touch: touch, turn: Double(step) * 38))
                .frame(width: TransportSides.button, height: TransportSides.button)
        }
        .accessibilityLabel(step > 0 ? L("Avançar 15 segundos", "Forward 15 seconds") : L("Voltar 15 segundos", "Back 15 seconds"))
    }

    private func shuffle(_ isOn: Bool) -> some View {
        mode("shuffle", isOn: isOn, label: L("Ordem aleatória", "Shuffle")) { model.toggleShuffle() }
    }

    private func repeats(_ mode: NowPlaying.RepeatMode) -> some View {
        let label = switch mode {
        case .off: L("Repetir", "Repeat")
        case .all: L("Repetindo tudo", "Repeating everything")
        case .one: L("Repetindo esta", "Repeating this one")
        }
        return self.mode(mode == .one ? "repeat.1" : "repeat", isOn: mode != .off, label: label) { model.turnRepeat() }
    }

    /// Something that stays on: in the colour of the cover, with a dot for who does not see the colour.
    private func mode(_ symbol: String, isOn: Bool, label: String, action: @escaping @MainActor () -> Void) -> some View {
        TouchButton(in: RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous), action: action) { touch in
            Image(systemName: symbol)
                .font(NTheme.Fonts.symbol(14, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(isOn ? track.art.colors.mark.color : touch.isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                .modifier(GivesWay(touch: touch))
                .frame(width: TransportSides.corner, height: TransportSides.button)
                .overlay(alignment: .bottom) {
                    if isOn { Circle().fill(track.art.colors.mark.color).frame(width: 3.5, height: 3.5).padding(.bottom, 3).transition(.scale) }
                }
        }
        .nAnimation(.control, value: isOn)
        .nTooltip(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Which buttons go beside play, and the room they take.
nonisolated struct TransportSides: Hashable, Sendable {
    static let play: CGFloat = 46
    static let button: CGFloat = 36
    /// At the ends of the row, for what stays on.
    static let corner: CGFloat = 30
    /// Beside the symbol in it.
    static let cornerMargin: CGFloat = 7

    var previous: Bool
    var next: Bool
    var hasSkips: Bool
    var hasTracks: Bool { previous || next }

    /// Fifteen seconds are for what is talked or watched, and for what has nothing else to go to.
    init(_ playing: NowPlaying, canSkip: Bool) {
        previous = playing.commands.contains(.previous)
        next = playing.commands.contains(.next)
        hasSkips = canSkip && (playing.kind != .music || !(previous || next))
    }

    /// With everything on, beside a wide video, they come closer.
    var spacing: CGFloat { hasTracks && hasSkips ? 4 : 12 }

    var width: CGFloat {
        let pairs: CGFloat = (hasTracks ? 1 : 0) + (hasSkips ? 1 : 0)
        return Self.corner * 2 + Self.play + pairs * 2 * (Self.button + spacing)
    }
}

/// Each button gives way in its own direction and springs back.
private struct GivesWay: ViewModifier {
    let touch: Touch
    var slide: CGFloat = 0
    /// In degrees.
    var turn = 0.0
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let moves = touch.isPressed && !reduceMotion
        content
            .rotationEffect(.degrees(moves ? turn : 0))
            .offset(x: moves ? slide : 0)
            .scaleEffect(moves ? 0.86 : touch.isHovered && !reduceMotion ? 1.06 : 1)
            .opacity(touch.isPressed && reduceMotion ? 0.6 : 1)
            // In at once, back with a bounce.
            .animation(touch.isPressed ? .easeOut(duration: 0.07) : .spring(response: 0.34, dampingFraction: 0.48), value: touch)
    }
}
