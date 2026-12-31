import Foundation
import NocthlyCore

/// The AppleScript for each player, and what comes back.
///
/// It runs in `/usr/bin/osascript`: in the app it would hold the main thread for as long as the player takes to answer.
/// No text from outside goes into a script, only numbers and words written here.
enum PlayerScript {
    enum Outcome: Hashable, Sendable {
        case text(String)
        /// macOS does not let this app control that one.
        case denied
        case failed

        init(_ answer: Program.Answer?) {
            guard let answer else { self = .failed; return }
            guard answer.end == .code(0) else {
                self = String(decoding: answer.errors, as: UTF8.self).contains("(-1743)") ? .denied : .failed
                return
            }
            let text = String(decoding: answer.output, as: UTF8.self)
            self = .text(text.hasSuffix("\n") ? String(text.dropLast()) : text)
        }
    }

    static func run(_ script: String) async -> Outcome {
        Outcome(await Program.run(URL(filePath: "/usr/bin/osascript"), ["-e", script], within: .seconds(8)))
    }

    /// `nil` for what the player has no word for.
    static func control(_ player: ScriptablePlayer, _ command: MediaCommand) -> String? {
        let action: String? = switch (player, command) {
        case (.quickTime, .play): "play nTrack"
        case (.quickTime, .pause): "pause nTrack"
        case (.quickTime, .seek(let position)): "set current time of nTrack to \(seconds(position))"
        case (.quickTime, _): nil
        // The only word of VLC for both, and it does the opposite of what goes on.
        case (.vlc, .play): "if not playing then play"
        case (.vlc, .pause): "if playing then play"
        case (.vlc, .next): "next"
        case (.vlc, .previous): "previous"
        // It counts whole seconds, and does nothing for the first of them.
        case (.vlc, .seek(let position)): "set current time to \(max(Int(position), 1))"
        case (.vlc, _): nil
        case (_, .play): "play"
        case (_, .pause): "pause"
        case (_, .next): "next track"
        // The button of Music and TV: to the start of this one first.
        case (.music, .previous), (.tv, .previous): "back track"
        case (.spotify, .previous): "previous track"
        case (_, .seek(let position)): "set player position to \(seconds(position))"
        case (.music, .setShuffle(let isOn)): "set shuffle enabled to \(isOn)"
        case (.spotify, .setShuffle(let isOn)): "set shuffling to \(isOn)"
        case (.music, .setRepeat(let mode)): "set song repeat to \(mode.rawValue)"
        // It cannot be told to repeat one song, only to repeat.
        case (.spotify, .setRepeat(let mode)): "set repeating to \(mode == .all)"
        case (.tv, .setShuffle), (.tv, .setRepeat), (_, .toggle), (_, .skip): nil
        }
        return action.map { """
        with timeout of 5 seconds
        tell application id "\(player.id)"
        \(player == .quickTime ? movie + "\n" : "")\($0)
        end tell
        end timeout
        """ }
    }

    /// QuickTime Player has a movie for each window: the one that plays, or the one in front.
    private static let movie = """
    set nTrack to document 1
    repeat with nMovie in documents
    if playing of nMovie then set nTrack to contents of nMovie
    end repeat
    """

    /// With a point in every language, which is the only way AppleScript reads a fraction.
    private static func seconds(_ position: TimeInterval) -> String {
        let thousandths = Int((position * 1000).rounded())
        return "\(thousandths / 1000)." + String(thousandths % 1000 + 1000).dropFirst()
    }

    // MARK: - What plays

    struct Details: Hashable, Sendable {
        var isPlaying: Bool
        var position: TimeInterval
        /// `nil` when the player has no word for it.
        var isShuffled: Bool?
        var repeatMode: NowPlaying.RepeatMode?
        var trackID: String
        /// Empty when the player does not say: Music cannot name a song that is streamed on macOS 26.0 to 26.2.
        var title: String
        var artist: String
        var album: String
        var duration: TimeInterval?
        /// Where Spotify keeps it.
        var cover: String
    }

    enum Reading: Hashable, Sendable {
        case stopped
        case details(Details)
    }

    /// What a player calls the things that are asked of it.
    private struct Words {
        /// Before anything else. It may answer that nothing plays.
        var start = "if player state is stopped then return \"stopped\"\nset nTrack to missing value\ntry\nset nTrack to current track\nend try"
        var isPlaying = "player state is playing"
        var position = "player position"
        /// Sets `nOrder` and `nAgain`, which are empty for a player without them.
        var order = ""
        var id = "persistent ID of nTrack", title = "name of nTrack", artist = "\"\"", album = "\"\""
        /// In thousandths.
        var length = "(duration of nTrack) * 1000"
        var cover = "\"\""

        init(_ player: ScriptablePlayer) {
            switch player {
            case .music:
                order = "if shuffle enabled then set nOrder to \"1\"\nif song repeat is one then set nAgain to \"one\"\nif song repeat is all then set nAgain to \"all\""
                (artist, album) = ("artist of nTrack", "album of nTrack")
            case .spotify:
                order = "if shuffling then set nOrder to \"1\"\nif repeating then set nAgain to \"all\""
                (id, artist, album) = ("id of nTrack", "artist of nTrack", "album of nTrack")
                // In thousandths already, although its dictionary says seconds.
                length = "duration of nTrack"
                cover = "artwork url of nTrack"
            case .tv:
                artist = "show of nTrack"
            case .quickTime:
                start = "if (count of documents) is 0 then return \"stopped\"\n" + movie
                isPlaying = "playing of nTrack"
                position = "current time of nTrack"
                id = "\"\""
            case .vlc:
                start = "if (not playing) and (current time) < 0 then return \"stopped\""
                isPlaying = "playing"
                position = "current time"
                (id, title) = ("\"\"", "name of current item")
                length = "(duration of current item) * 1000"
            }
        }
    }

    /// Times travel in thousandths, without a fraction: AppleScript writes the comma of the person's region.
    static func details(_ player: ScriptablePlayer) -> String {
        let words = Words(player)
        let order = words.order.isEmpty ? "" : "try\nset nOrder to \"0\"\nset nAgain to \"off\"\n\(words.order)\nend try\n"
        let facts = [words.id, words.title, words.artist, words.album, "(\(words.length)) as integer", words.cover]
        return """
        set nMark to character id 31
        set nPlace to 0
        set nAgain to ""
        set nOrder to ""
        with timeout of 5 seconds
        tell application id "\(player.id)"
        \(words.start)
        set nState to "paused"
        if \(words.isPlaying) then set nState to "playing"
        try
        set nPlace to ((\(words.position)) * 1000) as integer
        end try
        \(order)set nAnswer to nState & nMark & nPlace & nMark & nOrder & nMark & nAgain
        \(facts.map { "set nFact to \"\"\ntry\nset nFact to \($0)\nend try\nset nAnswer to nAnswer & nMark & nFact" }.joined(separator: "\n"))
        return nAnswer
        end tell
        end timeout
        """
    }

    static func reading(_ text: String) -> Reading? {
        if text == "stopped" { return .stopped }
        let parts = text.split(separator: "\u{1F}", omittingEmptySubsequences: false).map {
            $0 == "missing value" ? "" : Metadata.line(String($0))
        }
        guard parts.count == 10, ["playing", "paused"].contains(parts[0]) else { return nil }
        return .details(Details(
            isPlaying: parts[0] == "playing", position: (Double(parts[1]) ?? 0) / 1000, isShuffled: parts[2].isEmpty ? nil : parts[2] == "1",
            repeatMode: NowPlaying.RepeatMode(rawValue: parts[3]), trackID: parts[4], title: parts[5], artist: parts[6],
            album: parts[7], duration: Metadata.length(Double(parts[8]).map { $0 / 1000 }), cover: parts[9]
        ))
    }

    // MARK: - The cover in Music and TV

    /// `nil` for a player that has none, or that only says where it is.
    static func cover(of player: ScriptablePlayer) -> String? {
        guard player == .music || player == .tv else { return nil }
        return """
        with timeout of 5 seconds
        tell application id "\(player.id)" to return {persistent ID of current track, raw data of artwork 1 of current track}
        end timeout
        """
    }

    /// Reads `4B6F…, «data JPEGFFD8…»`. Whose cover it is comes along, because the player may still have the one before.
    static func cover(_ text: String) -> (trackID: String, picture: Data)? {
        guard let comma = text.firstIndex(of: ","), let start = text.range(of: "«data "), let end = text.lastIndex(of: "»"),
              comma < start.lowerBound, start.upperBound < end
        else { return nil }
        // Four letters say the type of the data. The rest is the data, two digits for each byte.
        let digits = text[start.upperBound..<end].utf8.dropFirst(4)
        var picture = Data(capacity: digits.count / 2), high: UInt8?
        for digit in digits {
            guard let value = Character(UnicodeScalar(digit)).hexDigitValue.map(UInt8.init) else { return nil }
            if let first = high { picture.append(first << 4 | value) }
            high = high == nil ? value : nil
        }
        guard high == nil, !picture.isEmpty else { return nil }
        return (text[..<comma].trimmingCharacters(in: .whitespaces), picture)
    }
}
