import Foundation
import NocthlyCore

/// Turns what the adapter says into what the player shows.
struct AdapterReader: Sendable {
    /// Nocthly itself. It plays the recordings it made, and the person who started one is already looking at it.
    let ownID: String?
    let name: @Sendable (String) -> String?
    private var usual: [String: NowPlaying.Kind] = [:]

    init(ownID: String?, name: @escaping @Sendable (String) -> String?) {
        self.ownID = ownID
        self.name = name
    }

    mutating func playing(_ reading: AdapterReading?) -> NowPlaying? {
        guard let reading, let title = reading.text("title"), let app = reading.app, app != ownID, !MediaApps.isSystemSound(app)
        else { return nil }
        let kind = MediaApps.kind(of: app, type: reading.text("mediaType"), shape: reading.shape, usual: usual[app])
        if reading.shape != nil { usual[app] = kind }
        // A live stream has no end, or one that is days away.
        let duration = reading.seconds("durationMicros", "duration").flatMap { $0 > 0 && $0 < 7 * 86_400 ? $0 : nil }
        let timeline = reading.timeline
        return NowPlaying(
            title: title, artist: reading.text("artist") ?? "", album: reading.text("album") ?? "",
            app: app, name: name(app) ?? MediaApps.fallbackName(of: app), kind: kind, artwork: reading.artwork,
            duration: duration, timeline: timeline,
            isShuffled: Self.isShuffled(reading), repeatMode: Self.repeatMode(reading),
            commands: AdapterCommand.kinds(accepted: reading.accepted, isPlaying: timeline.isPlaying, hasEnd: duration != nil)
        )
    }

    // The numbers of `MRAShuffleMode` and `MRARepeatMode` in MediaRemoteAdapter.h.
    private static func isShuffled(_ reading: AdapterReading) -> Bool? {
        switch reading.values["shuffleMode"]?.intValue {
        case 1: false
        case 2, 3: true
        default: nil
        }
    }

    private static func repeatMode(_ reading: AdapterReading) -> NowPlaying.RepeatMode? {
        switch reading.values["repeatMode"]?.intValue {
        case 1: .off
        case 2: .one
        case 3: .all
        default: nil
        }
    }
}

extension NowPlaying {
    init(
        title: String, artist: String, album: String, app: String, name: String, kind: Kind, artwork: Data?, duration: TimeInterval?,
        timeline: Timeline, isShuffled: Bool?, repeatMode: RepeatMode?, commands: Set<MediaCommand.Kind>
    ) {
        self.init(
            id: [app, title, artist].joined(separator: "\u{1F}"), kind: kind, title: title, artist: artist, album: album,
            appID: app, appName: name, artwork: artwork, duration: duration, elapsed: max(timeline.elapsed, 0),
            measuredAt: timeline.measuredAt, rate: timeline.rate, isPlaying: timeline.isPlaying, isShuffled: isShuffled,
            repeatMode: repeatMode, commands: commands
        )
    }
}
