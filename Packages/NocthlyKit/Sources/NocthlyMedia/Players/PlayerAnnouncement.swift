import Foundation
import NocthlyCore

/// The players that can be followed and controlled without the adapter.
enum ScriptablePlayer: String, CaseIterable, Sendable {
    case music = "com.apple.Music", spotify = "com.spotify.client"

    var id: String { rawValue }

    /// What it tells every app when it starts, stops or changes what plays.
    var announcement: String {
        switch self {
        case .music: "com.apple.Music.playerInfo"
        case .spotify: "com.spotify.client.PlaybackStateChanged"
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
        func text(_ key: String) -> String {
            String((info[key] as? String ?? "").prefix(500)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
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
            duration = Self.length(number("Total Time").map { $0 / 1000 })
        case .spotify:
            // Seconds in the old versions and thousandths in the new ones. No track has more than eight hours.
            duration = Self.length(number("Duration").map { $0 >= 30_000 ? $0 / 1000 : $0 })
            trackID = info["Track ID"] as? String
            position = number("Playback Position").flatMap { $0 >= 0 && $0 <= duration ?? .infinity ? $0 : nil }
        }
    }

    private static func length(_ seconds: Double?) -> TimeInterval? { seconds.flatMap { $0 > 0 && $0.isFinite ? $0 : nil } }
}

enum PlayerEvent: Sendable {
    case announced(PlayerAnnouncement)
    /// The player was closed.
    case ended(ScriptablePlayer)
}
