import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What plays on the Mac, in one line that opens the player. Nothing at all while nothing plays.
struct PlayingLine: View {
    let media: any MediaService
    let onOpen: @MainActor () -> Void

    var body: some View {
        NPlayingReader(media) { track in
            let playing = track.playing
            HStack(spacing: NTheme.Space.m) {
                NRow(playing.title.isEmpty ? playing.appName : playing.title, subtitle: playing.artist, isInline: true, action: onOpen) {
                    NMediaCover(track, radius: NTheme.Radius.small).frame(width: 28, height: 28)
                }
                .accessibilityHint(L("Abre o player", "Opens the player"))
                if let command = playing.toggling {
                    NIconButton(
                        playing.isPlaying ? "pause.fill" : "play.fill", label: playing.isPlaying ? L("Pausar", "Pause") : L("Tocar", "Play")
                    ) { Task { await media.send(command) } }
                }
            }
            .padding(.top, NTheme.Space.s)
        }
    }
}
