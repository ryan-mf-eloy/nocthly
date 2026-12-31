import Foundation

/// What is playing on the Mac, in whatever app.
public struct NowPlaying: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable {
        case music, video, podcast
    }

    public enum RepeatMode: String, Hashable, Sendable {
        case off, one, all
    }

    /// Stays the same while the same thing plays.
    public var id: String
    public var kind: Kind
    public var title: String
    /// Who sings it, or who published it.
    public var artist: String
    public var album: String
    /// The app the person sees, not a helper of it.
    public var appID: String
    public var appName: String
    /// An encoded picture. Often arrives a moment after the rest.
    public var artwork: Data?
    /// `nil` for something without an end, such as a live stream.
    public var duration: TimeInterval?
    /// Where it was at `measuredAt`. See `position(at:)`.
    public var elapsed: TimeInterval
    public var measuredAt: Date
    /// 1 is normal speed.
    public var rate: Double
    public var isPlaying: Bool
    /// `nil` when the app does not say.
    public var isShuffled: Bool?
    public var repeatMode: RepeatMode?
    /// Only what the app accepts now.
    public var commands: Set<MediaCommand.Kind>

    public init(
        id: String, kind: Kind = .music, title: String, artist: String = "", album: String = "", appID: String, appName: String,
        artwork: Data? = nil, duration: TimeInterval? = nil, elapsed: TimeInterval = 0, measuredAt: Date = Date(), rate: Double = 1,
        isPlaying: Bool = true, isShuffled: Bool? = nil, repeatMode: RepeatMode? = nil,
        commands: Set<MediaCommand.Kind> = [.toggle, .next, .previous, .seek]
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.artist = artist
        self.album = album
        self.appID = appID
        self.appName = appName
        self.artwork = artwork
        self.duration = duration
        self.elapsed = elapsed
        self.measuredAt = measuredAt
        self.rate = rate
        self.isPlaying = isPlaying
        self.isShuffled = isShuffled
        self.repeatMode = repeatMode
        self.commands = commands
    }

    /// Where it is at a given moment, without asking the app again.
    public func position(at date: Date) -> TimeInterval {
        let moved = isPlaying ? max(date.timeIntervalSince(measuredAt), 0) * rate : 0
        return min(max(elapsed + moved, 0), duration ?? .infinity)
    }
}

public enum MediaCommand: Hashable, Sendable {
    case toggle, play, pause, next, previous
    /// Seconds from the start.
    case seek(TimeInterval)
    /// Seconds from here, back when negative.
    case skip(TimeInterval)
    case setShuffle(Bool)
    case setRepeat(NowPlaying.RepeatMode)

    public enum Kind: String, CaseIterable, Hashable, Sendable {
        case toggle, play, pause, next, previous, seek, skip, shuffle, repeats
    }

    public var kind: Kind {
        switch self {
        case .toggle: .toggle
        case .play: .play
        case .pause: .pause
        case .next: .next
        case .previous: .previous
        case .seek: .seek
        case .skip: .skip
        case .setShuffle: .shuffle
        case .setRepeat: .repeats
        }
    }
}

/// Where the app gets it from.
public enum MediaSourceState: Hashable, Sendable {
    case off
    /// Every app.
    case everyApp
    /// Only the players that can be asked directly: this macOS closed the other way, or the person chose so.
    case someApps
    /// macOS did not let the app control `app`. The switch is in System Settings.
    case denied(app: String)
}

/// Follows `AppSettings.Player` by itself.
public protocol MediaService: Sendable {
    /// Current value first, then every change. `nil` when nothing plays.
    func nowPlaying() -> AsyncStream<NowPlaying?>
    func state() -> AsyncStream<MediaSourceState>
    /// Shows the result in `nowPlaying` before the app confirms it.
    func send(_ command: MediaCommand) async
    /// Players that are installed, to open one when nothing plays.
    func players() async -> [MediaPlayerApp]
    /// Brings the app that plays to the front, or opens a player.
    @MainActor func openApp(_ id: String)
}

public struct MediaPlayerApp: Hashable, Identifiable, Sendable {
    /// Bundle identifier.
    public var id: String
    public var name: String
    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}
