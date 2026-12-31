import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import SwiftUI

public enum PlayerScenes {
    public static func all() -> [SnapshotScene] {
        [
            scene("player-music", Samples.song),
            scene("player-video", Samples.video),
            scene("player-podcast", Samples.podcast),
            scene("player-live", Samples.live),
            scene("player-paused", Samples.paused),
            scene("player-scrubbing", Samples.song, drag: 0.62),
            // Covers of every kind, and none.
            scene("player-grey", Samples.grey),
            scene("player-no-cover", Samples.bare),
            scene("player-video-no-cover", Samples.bareVideo),
            scene("player-tall-video", Samples.tall),
            // Texts that do not fit, and an app that accepts little.
            scene("player-long", Samples.long),
            scene("player-few-controls", Samples.plain),
            // Nothing playing.
            scene("player-last", nil, last: Samples.song),
            scene("player-empty", nil),
            // What gets in the way.
            scene("player-some-apps", nil, state: .someApps),
            scene("player-denied", Samples.song, state: .denied(app: Samples.song.appName)),
            scene("player-denied-empty", nil, state: .denied(app: "Spotify")),
            scene("player-unavailable", nil, state: .unavailable),
            scene("player-off", nil, state: .off),
            // The closed notch.
            compact("player-compact", Samples.song),
            compact("player-compact-paused", Samples.paused),
            compact("player-compact-no-cover", Samples.bare),
            notice("player-notice", Samples.song),
            notice("player-notice-long", Samples.long),
        ]
    }

    private static func scene(
        _ name: String, _ playing: NowPlaying?, last: NowPlaying? = nil, state: MediaSourceState = .everyApp, drag: Double? = nil
    ) -> SnapshotScene {
        let notch = NotchModel()
        notch.send(.open(.player))
        let memory = PlayerMemory()
        if let last { memory.remember(last) }
        let model = PlayerModel(
            services: services(playing, state), notch: notch, settings: SettingsStore(fileURL: nil), memory: memory,
            fixedNow: DemoData.now, fixedDrag: drag
        )
        return SnapshotScene(name, size: NotchLayout.size(for: .player)) { PlayerRootView(model: model).nocthlyEnvironment() }
    }

    private static func compact(_ name: String, _ playing: NowPlaying) -> SnapshotScene {
        let ear = NotchLayout.compactEarWidth, services = services(playing)
        return SnapshotScene(name, size: CGSize(width: ear * 2 + 185, height: 32)) {
            HStack(spacing: 0) {
                PlayerCompactLeading(services: services).frame(width: ear)
                Color.clear
                PlayerCompactTrailing(services: services).frame(width: ear)
            }
            .nocthlyEnvironment()
        }
    }

    /// The part of the notch below the camera housing.
    private static func notice(_ name: String, _ playing: NowPlaying) -> SnapshotScene {
        let peek = TrackNotice.peek(for: playing, id: UUID())
        return SnapshotScene(name, size: NotchLayout.size(for: .peek(peek), notch: .zero)) {
            TrackNotice(services: services(playing), peek: peek) {}.nocthlyEnvironment()
        }
    }

    private static func services(_ playing: NowPlaying?, _ state: MediaSourceState = .everyApp) -> AppServices {
        var services = AppServices.demo()
        services.media = DemoMedia(playing, state: state)
        return services
    }
}

/// Everything that can be playing, all of it invented.
private enum Samples {
    static var song: NowPlaying { with(DemoData.song) { $0.artwork = SampleCovers.night } }
    static var video: NowPlaying { with(DemoData.video) { $0.artwork = SampleCovers.film } }

    // With names of their own: a track whose cover was seen once keeps it, also when it comes without one.
    static var bare: NowPlaying { with(DemoData.song) { $0.id = "bare" } }
    static var bareVideo: NowPlaying { with(DemoData.video) { $0.id = "bare-video" } }

    static var paused: NowPlaying {
        with(DemoData.song) {
            $0.id = "paused"
            $0.title = "Slow Harbour"
            $0.artist = "Lena Marsh"
            $0.album = "Tides"
            $0.artwork = SampleCovers.sun
            $0.isPlaying = false
            $0.isShuffled = false
            $0.repeatMode = .one
        }
    }

    static var grey: NowPlaying {
        with(DemoData.song) {
            $0.id = "grey"
            $0.title = "Quiet Hours"
            $0.artist = "Ada Winters"
            $0.album = "Quiet Hours"
            $0.artwork = SampleCovers.grey
        }
    }

    static var podcast: NowPlaying {
        NowPlaying(
            id: "podcast", kind: .podcast, title: L("Por que esquecemos o que lemos", "Why we forget what we read"),
            artist: L("Duas Vozes", "Two Voices"), appID: "com.apple.podcasts", appName: "Podcasts", artwork: SampleCovers.voices,
            duration: 3_912, elapsed: 1_284, measuredAt: DemoData.now, commands: [.toggle, .seek, .skip, .next, .previous]
        )
    }

    static var live: NowPlaying {
        NowPlaying(
            id: "live", kind: .video, title: L("O porto agora", "The harbour now"), artist: L("Câmeras da Costa", "Coast Cameras"),
            appID: "com.apple.Safari", appName: "Safari", artwork: SampleCovers.harbour, duration: nil, elapsed: 5_210,
            measuredAt: DemoData.now, commands: [.toggle]
        )
    }

    static var tall: NowPlaying {
        with(DemoData.video) {
            $0.id = "tall"
            $0.title = L("Três nós em um minuto", "Three knots in a minute")
            $0.artist = L("Oficina da Ana", "Ana's Workshop")
            $0.artwork = SampleCovers.tall
            $0.duration = 58
            $0.elapsed = 21
        }
    }

    static var long: NowPlaying {
        with(DemoData.song) {
            $0.id = "long"
            $0.title = L(
                "O dia em que a cidade inteira parou para ouvir (ao vivo no Teatro do Porto, versão completa com orquestra)",
                "The day the whole city stopped to listen (live at the Harbour Theatre, complete version with orchestra)"
            )
            $0.artist = L("Orquestra dos Encontros Improváveis e convidados", "Orchestra of Unlikely Encounters and Guests")
            $0.album = L("Noites de Verão, volume 2", "Summer Nights, Volume 2")
            $0.artwork = SampleCovers.sun
            $0.duration = 4_325
            $0.elapsed = 3_790
        }
    }

    /// A page of the browser that says little and accepts little.
    static var plain: NowPlaying {
        NowPlaying(
            id: "plain", title: L("Chuva na janela", "Rain on the window"), appID: "com.apple.Safari", appName: "Safari", duration: 1_800, elapsed: 640,
            measuredAt: DemoData.now, commands: [.toggle, .seek]
        )
    }

    private static func with(_ playing: NowPlaying, _ change: (inout NowPlaying) -> Void) -> NowPlaying {
        var playing = playing
        change(&playing)
        return playing
    }
}
