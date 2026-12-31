import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The cover: a thing that lies on the panel, leans towards the pointer and leads to the app that plays it.
struct PlayerCover: View {
    let model: PlayerModel
    let track: PlayingTrack
    let size: CGSize
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var pointer: UnitPoint?

    var body: some View {
        let isPlaying = model.playing?.isPlaying == true
        TouchButton(in: Self.shape) { model.open(track.playing.appID) } surface: { touch in
            sheet
                .scaleEffect(touch.isPressed && !reduceMotion ? 0.97 : 1)
                .opacity(touch.isPressed && reduceMotion ? 0.8 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.6), value: touch.isPressed)
        }
        .onContinuousHover { phase in
            switch phase {
            case .active(let place): pointer = UnitPoint(x: place.x / size.width, y: place.y / size.height)
            case .ended: pointer = nil
            }
        }
        .shadow(color: track.art.colors.first.color.opacity(isPlaying ? 0.6 : 0.25), radius: 24, y: 10)
        .shadow(color: .black.opacity(0.45), radius: 7, y: 4)
        .scaleEffect(isPlaying || reduceMotion ? 1 : 0.94)
        .phaseAnimator([0, 1, 0] as [CGFloat], trigger: model.push.count) { [step = CGFloat(model.push.step), reduceMotion] cover, phase in
            cover.offset(x: reduceMotion ? 0 : -phase * step * 8)
        } animation: { phase in
            phase == 1 ? .easeOut(duration: 0.09) : .spring(response: 0.32, dampingFraction: 0.5)
        }
        .animation(reduceMotion ? NMotion.fade : .spring(response: 0.42, dampingFraction: 0.7), value: isPlaying)
        .nTooltip(L("Ir para \(track.playing.appName)", "Go to \(track.playing.appName)"))
        .accessibilityLabel(L("Capa. Ir para \(track.playing.appName)", "Cover. Go to \(track.playing.appName)"))
    }

    private static let shape = RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous)

    private var sheet: some View {
        ZStack {
            CoverPicture(track.art, kind: track.playing.kind)
                .id(Face(id: track.playing.id, hasImage: track.art.image != nil))
                .transition(.track(model.way, width: size.width))
        }
        .frame(width: size.width, height: size.height)
        .overlay { gloss }
        .clipShape(Self.shape)
        // The edge that catches the light, brighter at the top.
        .overlay {
            Self.shape.strokeBorder(
                LinearGradient(colors: [NTheme.textPrimary.opacity(0.32), NTheme.textPrimary.opacity(0.06)], startPoint: .top, endPoint: .bottom),
                lineWidth: NTheme.hairline
            )
        }
        .rotation3DEffect(.degrees(lean.x), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .rotation3DEffect(.degrees(lean.y), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: pointer)
        .trackAnimation(value: Face(id: track.playing.id, hasImage: track.art.image != nil))
    }

    private struct Face: Hashable {
        var id: String
        var hasImage: Bool
    }

    /// In degrees. A little is enough to feel that it is there.
    private var lean: CGPoint {
        guard let pointer, !reduceMotion else { return .zero }
        return CGPoint(x: (pointer.x - 0.5) * 9, y: (0.5 - pointer.y) * 9)
    }

    @ViewBuilder private var gloss: some View {
        if let pointer {
            RadialGradient(
                colors: [NTheme.textPrimary.opacity(0.16), NTheme.textPrimary.opacity(0)], center: pointer, startRadius: 0,
                endRadius: max(size.width, size.height) * 0.7
            )
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }
}
