import Foundation
import NocthlyCore
import Testing
#if os(macOS)
import AppKit
#endif
@testable import NocthlyMedia

@Suite struct PlayingStateTests {
    private var state = PlayingState()

    /// - Returns: Whether what is shown changed.
    @discardableResult private mutating func hear(_ playing: NowPlaying?, at seconds: TimeInterval) -> Bool {
        state.receive(playing, at: start + seconds)
    }

    private mutating func ask(_ command: MediaCommand, at seconds: TimeInterval) -> PlayingState.Expectation {
        state.expect(command, at: start + seconds)
    }

    private func position(at seconds: TimeInterval) -> TimeInterval? { state.shown?.position(at: start + seconds) }

    @Test mutating func sayingTheSameChangesNothing() {
        #expect(hear(song(), at: 0) == true)
        #expect(hear(song(), at: 0.1) == false)
        // Measured again a little later, where it had to be, give or take some milliseconds.
        #expect(hear(song(at: 30.02, measured: start + 30), at: 30) == false)
        #expect(hear(song(at: 95, measured: start + 31), at: 31) == true)
        #expect(hear(nil, at: 40) == false)
    }

    @Test mutating func aPauseBetweenTwoSongsIsNotTheEnd() {
        hear(song(), at: 0)
        #expect(hear(nil, at: 200) == false)
        #expect(state.deadline == start + 201)
        #expect(hear(song("Glass Rivers", measured: start + 200.6), at: 200.6) == true)
        #expect(state.deadline == nil)
        #expect(state.shown?.title == "Glass Rivers")

        hear(nil, at: 300)
        #expect(state.advance(to: start + 300.5) == false)
        #expect(state.shown != nil)
        #expect(state.advance(to: start + 301) == true)
        #expect(state.shown == nil)
        #expect(state.deadline == nil)
    }

    @Test mutating func keepsItsIdentityWhileItPlays() {
        hear(song(by: ""), at: 0)
        let id = state.shown?.id
        hear(song(artwork: picture(60, 60)), at: 1)
        #expect(state.shown?.id == id)
        #expect(state.shown?.artist == "The Paper Moons")
        // A line without the cover does not take it away.
        hear(song(isPlaying: false), at: 60)
        #expect(state.shown?.id == id)
        #expect(state.shown?.artwork == picture(60, 60))

        hear(song(by: "Somebody Else"), at: 80)
        #expect(state.shown?.id != id)
        #expect(state.shown?.artwork == nil)
    }

    @Test mutating func aCommandIsShownAtOnceAndAgreedLater() {
        hear(song(), at: 0)
        let pause = ask(.toggle, at: 60)
        #expect(pause.command == .pause)
        #expect(pause.changed)
        #expect(state.shown?.isPlaying == false)
        #expect(position(at: 65) == 60)
        // The app did it, and says so in two steps.
        #expect(hear(song(at: 60, measured: start + 60.3, isPlaying: false), at: 60.3) == false)
        #expect(state.deadline == nil)
        #expect(position(at: 65) == 60)
    }

    @Test mutating func aRefusedCommandGoesBack() {
        hear(song(), at: 0)
        let pause = ask(.pause, at: 60)
        #expect(state.refuse(pause.id, at: start + 60.2) == true)
        #expect(state.shown?.isPlaying == true)
        #expect(position(at: 65) == 65)
    }

    @Test mutating func aCommandWithoutEffectGoesBackAfterTwoSeconds() {
        hear(song(), at: 0)
        _ = ask(.setShuffle(true), at: 10)
        #expect(state.shown?.isShuffled == true)
        // Something else is said meanwhile, and does not undo it.
        #expect(hear(song(artwork: picture(60, 60)), at: 11) == true)
        #expect(state.shown?.isShuffled == true)
        #expect(state.advance(to: start + 11.5) == false)
        #expect(state.advance(to: start + 12) == true)
        #expect(state.shown?.isShuffled == false)
    }

    @Test mutating func aSkipIsAPlace() {
        hear(song(), at: 0)
        #expect(ask(.skip(15), at: 60).command == .seek(75))
        #expect(ask(.skip(15), at: 60.5).command == .seek(90.5))
        // The position of before it was asked for does not take the line back.
        #expect(hear(song(), at: 60.6) == false)
        #expect(position(at: 61) == 91)
        #expect(hear(song(at: 90.5, measured: start + 60.75), at: 60.75) == false)
        #expect(state.deadline == nil)
        #expect(ask(.skip(-500), at: 61).command == .seek(0))
        #expect(ask(.seek(9_999), at: 61).command == .seek(200))
        #expect(ask(.seek(.nan), at: 61).command == .seek(0))
        #expect(ask(.skip(.infinity), at: 61).command == .seek(0))
    }

    @Test mutating func theNextSongStartsAtTheBeginning() {
        hear(song(), at: 0)
        _ = ask(.next, at: 60)
        #expect(position(at: 61) == 1)
        #expect(state.shown?.title == "Night Drive")
        hear(song("Glass Rivers", measured: start + 60.5), at: 60.5)
        #expect(state.deadline == nil)
        #expect(position(at: 61) == 0.5)
    }

    @Test mutating func whatWasAskedOfOneAppIsNotExpectedOfAnother() {
        hear(song(), at: 0)
        _ = ask(.pause, at: 60)
        hear(song("A video", in: "com.apple.Safari", at: 5, measured: start + 60.5), at: 60.5)
        #expect(state.shown?.isPlaying == true)
        #expect(state.deadline == nil)
    }
}

private let names = ["com.apple.Music": "Música", "com.spotify.client": "Spotify"]

@Suite struct ScriptedPlayersTests {
    private var players = ScriptedPlayers { names[$0] }

    private func news(_ player: ScriptablePlayer, _ info: [AnyHashable: Any]) throws -> PlayerEvent {
        .announced(try #require(PlayerAnnouncement(player, info)))
    }

    /// What Music says for each change, by the names other apps wrote down. Built by hand: it did not come from a Mac.
    private func music(_ state: String, _ title: String = "Night Drive") throws -> PlayerEvent {
        try news(.music, ["Player State": state, "Name": title, "Artist": "The Paper Moons", "Album": "City Lights", "Total Time": 214_000, "PersistentID": -77])
    }

    private func spotify(_ state: String, _ title: String = "Harbour", at position: Double = 12.5, track: String = "spotify:track:1") throws -> PlayerEvent {
        try news(.spotify, [
            "Player State": state, "Name": title, "Artist": "Low Tide", "Album": "Salt", "Duration": 187_500, "Track ID": track,
            "Playback Position": position, "Has Artwork": true,
        ])
    }

    @Test mutating func withoutAPositionThereIsNoLine() throws {
        players.receive(try music("Playing"), at: start)
        var playing = try #require(players.report.playing)
        #expect(playing.appName == "Música")
        #expect(playing.kind == .music)
        #expect(playing.isPlaying)
        #expect(playing.duration == nil)
        #expect(playing.commands == [.toggle, .play, .pause, .next, .previous, .shuffle, .repeats])

        // The next one was seen from its start.
        players.receive(try music("Playing", "Glass Rivers"), at: start + 30)
        playing = try #require(players.report.playing)
        #expect(playing.duration == 214)
        #expect(playing.position(at: start + 40) == 10)
        #expect(playing.commands.isSuperset(of: [.seek, .skip]))
    }

    @Test mutating func spotifySaysWhereItIs() throws {
        players.receive(try spotify("Playing"), at: start)
        let playing = try #require(players.report.playing)
        #expect(playing.duration == 187.5)
        #expect(playing.position(at: start + 1) == 13.5)
        players.receive(try spotify("Playing", "Tides, 12", track: "spotify:episode:9"), at: start + 9)
        #expect(players.report.playing?.kind == .podcast)
    }

    @Test mutating func showsTheLastOneThatStarted() throws {
        players.receive(try music("Playing"), at: start)
        players.receive(try spotify("Playing"), at: start + 10)
        #expect(players.current == .spotify)
        // Saying the same again is not starting.
        players.receive(try music("Playing"), at: start + 20)
        #expect(players.current == .spotify)
        players.receive(try spotify("Paused"), at: start + 30)
        #expect(players.current == .music)
        players.receive(try music("Stopped"), at: start + 40)
        #expect(players.current == .spotify)
        players.receive(.ended(.spotify), at: start + 50)
        #expect(players.report.playing == nil)
    }

    @Test mutating func whatThePlayerAnswersCompletesIt() throws {
        players.receive(try music("Playing"), at: start)
        let answer = ["playing", "61500", "1", "one", "A1B2", "Night Drive", "The Paper Moons", "City Lights", "214200", ""].joined(separator: "\u{1F}")
        guard case .details(let details) = PlayerScript.reading(answer) else {
            Issue.record("It was not stopped")
            return
        }
        players.receive(details, from: .music, at: start + 1)
        var playing = try #require(players.report.playing)
        #expect(playing.position(at: start + 2) == 62.5)
        #expect(playing.duration == 214.2)
        #expect(playing.isShuffled == true)
        #expect(playing.repeatMode == .one)

        // The cover of another song is not its own.
        players.receive(cover: picture(60, 60), of: "OTHER", from: .music)
        #expect(players.report.playing?.artwork == nil)
        #expect(players.trackWithoutCover(of: .music) == "A1B2")
        players.receive(cover: picture(60, 60), of: "A1B2", from: .music)
        #expect(players.trackWithoutCover(of: .music) == nil)

        // A pause keeps all of it, and the next song none of it but how the list is played.
        players.receive(try music("Paused"), at: start + 10)
        playing = try #require(players.report.playing)
        #expect(playing.artwork != nil)
        #expect(playing.position(at: start + 20) == 70.5)
        players.receive(try music("Playing", "Glass Rivers"), at: start + 30)
        #expect(players.report.playing?.artwork == nil)
        #expect(players.report.playing?.isShuffled == true)
    }

    @Test mutating func aSoundIsAStartAndAnEnd() throws {
        players.receive(.sounded(.tv, false), at: start)
        #expect(players.report.playing == nil)
        players.receive(.sounded(.tv, true), at: start)
        #expect(players.report.playing?.isPlaying == true)
        #expect(!players.report.isNamed)
        #expect(players.rest(of: .tv, at: start) == nil)

        let answer = ["playing", "60000", "", "", "4B6F", "The Long Way", "Harbour", "", "100000", ""].joined(separator: "\u{1F}")
        guard case .details(let details) = PlayerScript.reading(answer) else {
            Issue.record("It was not stopped")
            return
        }
        players.receive(details, from: .tv, at: start + 1)
        #expect(players.report.isNamed)
        #expect(players.rest(of: .tv, at: start + 11) == 30)
        players.receive(.sounded(.tv, false), at: start + 11)
        #expect(players.report.playing?.position(at: start + 30) == 70)
        #expect(players.rest(of: .tv, at: start + 30) == nil)

        // Music says more than its sound does, once it says anything.
        players.receive(try music("Paused"), at: start + 40)
        players.receive(.sounded(.music, true), at: start + 41)
        #expect(players.current == .tv || players.report.playing?.isPlaying == false)
    }

    @Test mutating func aSongThatWasOnlyHeardBeforeItsNameIsNotAtItsStart() throws {
        // It played when Nocthly opened, and the person pauses it.
        players.receive(.sounded(.music, true), at: start)
        players.receive(try music("Paused"), at: start + 40)
        #expect(players.report.playing?.isPlaying == false)
        #expect(players.report.playing?.duration == nil)
        #expect(players.report.playing?.commands.contains(.seek) == false)
        // The next one was seen starting.
        players.receive(try music("Playing", "Glass Rivers"), at: start + 60)
        #expect(players.report.playing?.duration != nil)
        #expect(players.report.playing?.position(at: start + 65) == 5)
    }

    @Test mutating func aPlayerItMayNotControlHasNoButtons() throws {
        players.receive(try spotify("Playing"), at: start)
        players.denied = [.spotify]
        #expect(players.report.playing?.commands == [])
        #expect(players.report.playing?.title == "Harbour")
    }
}

@Suite struct PlayerWordsTests {
    @Test func whatIsAnnouncedIsNotTrusted() throws {
        #expect(PlayerAnnouncement(.music, [:]) == nil)
        #expect(PlayerAnnouncement(.music, ["Player State": 3]) == nil)
        #expect(PlayerAnnouncement(.music, ["Player State": "Dancing", "Name": "x"]) == nil)
        let odd = try #require(PlayerAnnouncement(.spotify, [
            "Player State": "Playing", "Name": String(repeating: "x", count: 90_000), "Artist": 12, "Duration": -5, "Playback Position": Double.nan, 7: "seven",
        ]))
        #expect(odd.title.count == 500)
        #expect(odd.artist == "")
        #expect(odd.duration == nil)
        #expect(odd.position == nil)
        // The place on the line is counted in whole thousandths, and there is no number for so many.
        #expect(PlayerAnnouncement(.music, ["Player State": "Playing", "Name": "x", "Total Time": 1e300])?.duration == nil)
        #expect(PlayerAnnouncement(.spotify, ["Player State": "Playing", "Name": "x", "Duration": 1e300])?.duration == nil)
    }

    @Test func anAnswerThatIsNotOneIsNothing() {
        #expect(PlayerScript.reading("") == nil)
        #expect(PlayerScript.reading("playing\u{1F}x") == nil)
        #expect(PlayerScript.reading("stopped") == .stopped)
    }

    @Test func aPlayerThatCannotNameTheSongStillSaysTheRest() {
        // Music does that with a song that is streamed, in some versions of macOS 26.
        let answer = ["paused", "9000", "0", "all", "missing value", "", "", "", "", ""].joined(separator: "\u{1F}")
        guard case .details(let details) = PlayerScript.reading(answer) else {
            Issue.record("It was read as something else")
            return
        }
        #expect(!details.isPlaying)
        #expect(details.position == 9)
        #expect(details.repeatMode == .all)
        #expect(details.trackID == "")
        #expect(details.duration == nil)
    }

    @Test func knowsWhyAScriptFailed() {
        func outcome(_ end: Program.End, _ errors: String = "", _ output: String = "") -> PlayerScript.Outcome {
            PlayerScript.Outcome(Program.Answer(end: end, output: Data(output.utf8), errors: Data(errors.utf8)))
        }
        #expect(outcome(.code(0), "", "stopped\n") == .text("stopped"))
        #expect(outcome(.code(1), "0:44: execution error: Not authorized to send Apple events to Music. (-1743)\n") == .denied)
        #expect(outcome(.code(1), "0:44: execution error: Music got an error: Can’t get current track. (-1728)\n") == .failed)
        #expect(outcome(.signal(15)) == .failed)
        #expect(PlayerScript.Outcome(nil) == .failed)
    }

    @Test func readsTheCoverOfMusic() {
        let answer = PlayerScript.cover("4B6F, «data PNGf89504E470D0A1A0A»")
        #expect(answer?.trackID == "4B6F")
        #expect(answer?.picture == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
        for text in ["", "4B6F", "4B6F, missing value", "4B6F, «data JPEG»", "4B6F, «data JPEG895»", "4B6F, «data JPEGZZ»", "«data JPEG89», 4B6F"] {
            #expect(PlayerScript.cover(text) == nil, "\(text)")
        }
    }

    @Test(arguments: ScriptablePlayer.allCases) func writesWhatAPlayerUnderstands(player: ScriptablePlayer) throws {
        func script(_ command: MediaCommand) -> String? { PlayerScript.control(player, command) }
        let seek = try #require(script(.seek(83.456)))
        switch player {
        case .vlc: #expect(seek.contains("set current time to 83\n"))
        // A Mac in Portuguese would write 83,456.
        case .quickTime: #expect(seek.contains("set current time of nTrack to 83.456\n"))
        case .music, .spotify, .tv: #expect(seek.contains("set player position to 83.456\n"))
        }
        #expect(seek.contains("tell application id \"\(player.id)\"\n"))
        // Exactly the buttons that are offered.
        let all: [MediaCommand] = [.play, .pause, .next, .previous, .seek(1), .setShuffle(true), .setRepeat(.all)]
        for command in all { #expect((script(command) != nil) == player.commands.contains(command.kind), "\(command)") }
        // These are turned into another command before.
        #expect(script(.toggle) == nil)
        #expect(script(.skip(15)) == nil)
    }

    @Test func whatEachPlayerIsAskedToDo() {
        #expect(PlayerScript.control(.vlc, .pause)?.contains("if playing then play\n") == true)
        #expect(PlayerScript.control(.vlc, .play)?.contains("if not playing then play\n") == true)
        // It takes no notice of a 0.
        #expect(PlayerScript.control(.vlc, .seek(0))?.contains("set current time to 1\n") == true)
        #expect(PlayerScript.control(.music, .seek(7.02))?.contains("set player position to 7.020\n") == true)
        #expect(PlayerScript.control(.music, .setRepeat(.all))?.contains("song repeat to all\n") == true)
        #expect(PlayerScript.control(.spotify, .setRepeat(.all))?.contains("repeating to true\n") == true)
    }

    #if os(macOS)
    /// AppleScript itself reads the words against the dictionaries of this Mac. Nothing is run.
    @Test(arguments: ScriptablePlayer.allCases) func theDictionaryHasTheWords(player: ScriptablePlayer) async throws {
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.id) != nil else { return }
        let commands: [MediaCommand] = [.play, .pause, .next, .previous, .seek(1), .setShuffle(true), .setRepeat(.one)]
        let scripts = [PlayerScript.details(player), PlayerScript.cover(of: player)] + commands.map { PlayerScript.control(player, $0) }
        for script in scripts.compactMap(\.self) {
            let output = FileManager.default.temporaryDirectory.appending(path: "nocthly-\(UUID().uuidString).scpt")
            defer { try? FileManager.default.removeItem(at: output) }
            let answer = await Program.run(URL(filePath: "/usr/bin/osacompile"), ["-o", output.path, "-e", script], within: .seconds(20))
            // One that took too long on a busy machine says nothing about the words.
            guard case .code(let code) = answer?.end else { continue }
            #expect(code == 0, "\(String(decoding: answer?.errors ?? Data(), as: UTF8.self))\n\(script)")
        }
    }
    #endif

    @Test(arguments: [
        ("https://i.scdn.co/image/ab67616d0000b273", true), ("http://i.scdn.co/image/ab67", false), ("https://i.scdn.co.evil.example/image/ab67", false),
        ("https://evil.example/image/ab67", false), ("https://user@i.scdn.co/image/ab67", false), ("https://i.scdn.co:8443/image/ab67", false),
        ("https://i.scdn.co/image/ab67?u=1", false), ("https://i.scdn.co/other/ab67", false), ("file:///etc/passwd", false), ("", false), ("missing value", false),
    ])
    func theCoverOfSpotifyComesFromSpotify(address: String, isGood: Bool) {
        #expect((SpotifyCover.address(address) != nil) == isGood)
    }
}
