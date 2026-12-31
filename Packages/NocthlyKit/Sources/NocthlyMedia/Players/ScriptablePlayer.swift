import Foundation
import NocthlyCore

/// The players with a scripting dictionary that says what plays. Any app may use one, once the person allows it.
///
/// Browsers are not here: their dictionaries know tabs, and at most that one makes a sound, but not what plays, where it
/// is or how to pause it.
enum ScriptablePlayer: String, CaseIterable, Sendable {
    case music = "com.apple.Music", spotify = "com.spotify.client", tv = "com.apple.TV", quickTime = "com.apple.QuickTimePlayerX"
    case vlc = "org.videolan.vlc"

    var id: String { rawValue }

    /// What it tells every app when it starts, stops or changes what plays. Nobody documents these names, so nothing
    /// depends on them alone. `nil` for a player that is not known to tell: its sound says when to ask.
    var announcement: String? {
        switch self {
        case .music: "com.apple.Music.playerInfo"
        case .spotify: "com.spotify.client.PlaybackStateChanged"
        case .tv, .quickTime, .vlc: nil
        }
    }

    /// The commands its dictionary has. Seeking also needs a length.
    var commands: Set<MediaCommand.Kind> {
        switch self {
        case .music, .spotify: [.toggle, .play, .pause, .next, .previous, .seek, .skip, .shuffle, .repeats]
        case .tv, .vlc: [.toggle, .play, .pause, .next, .previous, .seek, .skip]
        case .quickTime: [.toggle, .play, .pause, .seek, .skip]
        }
    }

    func kind(of trackID: String?) -> NowPlaying.Kind {
        switch self {
        case .music: .music
        case .spotify: trackID?.hasPrefix("spotify:episode:") == true ? .podcast : .music
        case .tv, .quickTime, .vlc: .video
        }
    }
}

/// What Music or Spotify told every app. Any app can send one in their name, so it decides nothing: it is shown while
/// there is nothing better, and it is the moment to ask the player itself.
struct PlayerAnnouncement: Hashable, Sendable {
    enum State: Sendable { case playing, paused, stopped }

    var player: ScriptablePlayer
    var state: State
    var title = ""
    var artist = ""
    var album = ""
    var duration: TimeInterval?
    var position: TimeInterval?
    /// `spotify:track:…`. Music announces a number that its AppleScript does not know.
    var trackID: String?

    init?(_ player: ScriptablePlayer, _ info: [AnyHashable: Any]) {
        func number(_ key: String) -> Double? { (info[key] as? NSNumber)?.doubleValue }
        func text(_ key: String) -> String { Metadata.line(info[key] as? String ?? "") }
        self.player = player
        switch info["Player State"] as? String {
        case "Playing": state = .playing
        case "Paused": state = .paused
        case "Stopped": state = .stopped
        default: return nil
        }
        title = text("Name")
        artist = text("Artist")
        album = text("Album")
        switch player {
        case .music:
            duration = Metadata.length(number("Total Time").map { $0 / 1000 })
        case .spotify:
            // Seconds in the old versions and thousandths in the new ones. No track has more than eight hours.
            duration = Metadata.length(number("Duration").map { $0 >= 30_000 ? $0 / 1000 : $0 })
            trackID = info["Track ID"] as? String
            position = number("Playback Position").flatMap { $0 >= 0 && $0 <= duration ?? .infinity ? $0 : nil }
        case .tv, .quickTime, .vlc: return nil
        }
    }
}

enum PlayerEvent: Sendable {
    case announced(PlayerAnnouncement)
    /// It began to make a sound, or stopped. macOS says so of every app.
    case sounded(ScriptablePlayer, Bool)
    /// The player was closed.
    case ended(ScriptablePlayer)
    /// Another app came to the front. The person may be back from System Settings.
    case switchedApp
}
