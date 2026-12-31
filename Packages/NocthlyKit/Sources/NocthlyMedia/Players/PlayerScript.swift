import Foundation
import NocthlyCore

/// The AppleScript for Music and Spotify, and what comes back.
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
        case (_, .play): "play"
        case (_, .pause): "pause"
        case (_, .next): "next track"
        // The button of Music: to the start of this one first.
        case (.music, .previous): "back track"
        case (.spotify, .previous): "previous track"
        case (_, .seek(let position)): "set player position to \(seconds(position))"
        case (.music, .setShuffle(let isOn)): "set shuffle enabled to \(isOn)"
        case (.spotify, .setShuffle(let isOn)): "set shuffling to \(isOn)"
        case (.music, .setRepeat(let mode)): "set song repeat to \(mode.rawValue)"
        // It cannot be told to repeat one song, only to repeat.
        case (.spotify, .setRepeat(let mode)): "set repeating to \(mode == .all)"
        case (_, .toggle), (_, .skip): nil
        }
        return action.map { "with timeout of 5 seconds\ntell application id \"\(player.id)\" to \($0)\nend timeout" }
    }

    /// With a point in every language, which is the only way AppleScript reads a fraction.
    private static func seconds(_ position: TimeInterval) -> String {
        let thousandths = Int((position * 1000).rounded())
        return "\(thousandths / 1000)." + String(thousandths % 1000 + 1000).dropFirst()
    }

    // MARK: - What plays

    struct Details: Hashable, Sendable {
        var isPlaying: Bool
        var position: TimeInterval
        var isShuffled: Bool
        var repeatMode: NowPlaying.RepeatMode
        var trackID: String
        /// Empty when the player does not say: Music cannot name a song that is streamed on macOS 26.0 to 26.2.
        var title: String
        var artist: String
        var album: String
        var duration: TimeInterval?
        /// Where Spotify keeps the cover.
        var cover: String
    }

    enum Reading: Hashable, Sendable {
        case stopped
        case details(Details)
    }

    /// Times travel in thousandths, without a fraction: AppleScript writes the comma of the person's region.
    static func details(_ player: ScriptablePlayer) -> String {
        let shuffle = player == .music ? "shuffle enabled" : "shuffling"
        let track = player == .music ? "persistent ID" : "id"
        let length = player == .music ? "((duration of nTrack) * 1000)" : "(duration of nTrack)"
        let again = player == .music
            ? "if song repeat is one then set nAgain to \"one\"\nif song repeat is all then set nAgain to \"all\""
            : "if repeating then set nAgain to \"all\""
        let facts = [
            track + " of nTrack", "name of nTrack", "artist of nTrack", "album of nTrack", "\(length) as integer",
            player == .music ? "\"\"" : "artwork url of nTrack",
        ]
        return """
        set nMark to character id 31
        set nPlace to 0
        set nAgain to "off"
        set nOrder to "0"
        with timeout of 5 seconds
        tell application id "\(player.id)"
        if player state is stopped then return "stopped"
        set nState to "paused"
        if player state is playing then set nState to "playing"
        try
        set nPlace to (player position * 1000) as integer
        end try
        try
        if \(shuffle) then set nOrder to "1"
        \(again)
        end try
        set nAnswer to nState & nMark & nPlace & nMark & nOrder & nMark & nAgain
        set nTrack to current track
        \(facts.map { "set nFact to \"\"\ntry\nset nFact to \($0)\nend try\nset nAnswer to nAnswer & nMark & nFact" }.joined(separator: "\n"))
        return nAnswer
        end tell
        end timeout
        """
    }

    static func reading(_ text: String) -> Reading? {
        if text == "stopped" { return .stopped }
        let parts = text.split(separator: "\u{1F}", omittingEmptySubsequences: false).map {
            $0 == "missing value" ? "" : $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard parts.count == 10, ["playing", "paused"].contains(parts[0]) else { return nil }
        return .details(Details(
            isPlaying: parts[0] == "playing", position: (Double(parts[1]) ?? 0) / 1000, isShuffled: parts[2] == "1",
            repeatMode: NowPlaying.RepeatMode(rawValue: parts[3]) ?? .off, trackID: parts[4], title: parts[5], artist: parts[6],
            album: parts[7], duration: Double(parts[8]).flatMap { $0 > 0 ? $0 / 1000 : nil }, cover: parts[9]
        ))
    }

    // MARK: - The cover in Music

    static let musicCover = """
    with timeout of 5 seconds
    tell application id "\(ScriptablePlayer.music.id)" to return {persistent ID of current track, raw data of artwork 1 of current track}
    end timeout
    """

    /// Reads `4B6F…, «data JPEGFFD8…»`. Whose cover it is comes along, because Music may still have the one before.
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
