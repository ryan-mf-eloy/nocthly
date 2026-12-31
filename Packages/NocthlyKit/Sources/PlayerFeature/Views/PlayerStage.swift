import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The cover, and beside it what it is, where it is and what can be done.
struct PlayerStage: View {
    let model: PlayerModel
    let track: PlayingTrack
    let layout: PlayerLayout

    var body: some View {
        let cover = layout.cover(for: track.playing.kind, ratio: track.art.ratio)
        HStack(spacing: PlayerLayout.gap) {
            PlayerCover(model: model, track: track, size: cover)
            VStack(alignment: .leading, spacing: 0) {
                TrackWords(playing: track.playing, way: model.way)
                Spacer(minLength: 0)
                if model.isOver { OverControls(model: model) } else { controls }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: layout.height)
        .trackAnimation(value: cover)
        .nAnimation(.control, value: model.isOver)
        .nAnimation(.control, value: model.isDenied)
        .padding(.top, PlayerLayout.top)
        .padding(.horizontal, NTheme.Space.inset)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var controls: some View {
        if let duration = track.playing.duration, duration > 0 {
            PlayerTimeline(model: model, playing: track.playing, duration: duration)
        } else {
            LiveLine(isPlaying: track.playing.isPlaying)
        }
        Spacer(minLength: 0)
        if model.isDenied { PlayerObstacle(model: model) } else { PlayerTransport(model: model, track: track) }
    }
}

/// The title large, and who it is from.
private struct TrackWords: View {
    let playing: NowPlaying
    let way: TrackWay

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 5) {
                Text(playing.shownTitle).nText(.display, NTheme.textPrimary).lineLimit(2)
                if !playing.byline.isEmpty { Text(playing.byline).nText(.reading, NTheme.textSecondary).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(playing.id)
            .transition(.track(way))
        }
        .trackAnimation(value: playing.id)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

nonisolated extension NowPlaying {
    /// A page that does not say what it plays is at least in some app.
    var shownTitle: String { title.isEmpty ? appName : title }

    /// Who it is from and, for music, the album, when it is not the name of the song again.
    var byline: String {
        let album = kind == .music && album != title && album != artist ? album : ""
        return [artist, album].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
