import Foundation
import NocthlyCore
import NocthlyDesign
@testable import PlayerFeature
import Testing

private func track(
    kind: NowPlaying.Kind = .music, duration: TimeInterval? = 200, elapsed: TimeInterval = 10.4, rate: Double = 1, isPlaying: Bool = true,
    commands: Set<MediaCommand.Kind> = [.toggle, .next, .previous, .seek]
) -> NowPlaying {
    NowPlaying(
        id: "a", kind: kind, title: "Night Drive", artist: "The Paper Moons", album: "City Lights", appID: "app", appName: "App",
        duration: duration, elapsed: elapsed, measuredAt: Date(timeIntervalSince1970: 1_000), rate: rate, isPlaying: isPlaying, commands: commands
    )
}

@Suite struct PlayerTimeTests {
    @Test(arguments: [(0.0, "0:00"), (7.9, "0:07"), (83, "1:23"), (600, "10:00"), (3_661, "1:01:01"), (-4, "0:00"), (.infinity, "0:00"), (.nan, "0:00")])
    func timesAreShort(seconds: TimeInterval, label: String) { #expect(PlayerTime.label(seconds) == label) }

    /// They would change one after the other if each rounded for itself.
    @Test func whatPassedAndWhatIsLeftAddUp() {
        for position in [0.0, 1.2, 83.5, 199.99] {
            let left = PlayerTime.remaining(at: position, of: 214.4)
            #expect(left == "\u{2212}" + PlayerTime.label(214 - position.rounded(.down)))
        }
        #expect(PlayerTime.remaining(at: 300, of: 214) == "\u{2212}0:00")
    }

    @MainActor @Test func timesAreSpokenInWords() {
        let before = AppLanguage.current
        defer { AppLanguage.current = before }
        AppLanguage.current = .portuguese
        #expect(PlayerTime.spoken(3_661) == "1 hora 1 minuto 1 segundo")
        AppLanguage.current = .english
        #expect(PlayerTime.spoken(125) == "2 minutes 5 seconds")
        #expect(PlayerTime.spoken(0) == "0 seconds")
    }
}

@Suite struct PlayerBeatTests {
    @Test func aLongSongIsDrawnAFewTimesASecond() {
        #expect(PlayerBeat(track(), pixels: 800)?.interval == 0.25)
        #expect(PlayerBeat(track(duration: 7_200), pixels: 800)?.interval == 1)
    }

    @Test func aShortOneNeverMoreThanTheEyeSees() {
        #expect(PlayerBeat(track(duration: 12, elapsed: 0), pixels: 800)?.interval == 1 / PlayerBeat.most)
        // Neither at any speed: a page can say it plays a hundred times as fast.
        for rate in [1.5, 2, 3, 16, 100] {
            let interval = PlayerBeat(track(duration: 12, elapsed: 0, rate: rate), pixels: 800)?.interval ?? 0
            #expect(interval >= 1 / PlayerBeat.most, "\(rate)")
        }
    }

    /// The app says that it is over a moment later, and until then the bar stays full.
    @Test func thereIsSomethingToDrawAfterTheEnd() throws {
        let playing = track()
        let beat = try #require(PlayerBeat(playing, pixels: 800))
        for late in [190.0, 200, 4_000] {
            let dates = Array(beat.dates(from: playing.measuredAt.addingTimeInterval(late)))
            #expect(dates.count == 1)
            #expect(dates.first.map(playing.position) == 200)
        }
    }

    @Test func nothingTicksWhileNothingMoves() {
        #expect(PlayerBeat(track(isPlaying: false), pixels: 800) == nil)
        #expect(PlayerBeat(track(rate: 0), pixels: 800) == nil)
        #expect(PlayerBeat(track(duration: nil), pixels: 800) == nil)
        #expect(PlayerBeat(track(elapsed: 200), pixels: 800) == nil)
    }

    @Test(arguments: [1.0, 1.5, 2])
    func everySecondStartsOnTime(rate: Double) throws {
        let playing = track(rate: rate)
        let beat = try #require(PlayerBeat(playing, pixels: 800))
        let dates = Array(beat.dates(from: playing.measuredAt).prefix(40))
        let shown = Set(dates.map { Int(playing.position(at: $0)) })
        // None is skipped, and each shows up as soon as it begins.
        #expect(shown.count == shown.max().map { $0 - 9 })
        for second in shown where second > 10 {
            let first = dates.first { Int(playing.position(at: $0)) == second }.map(playing.position) ?? 0
            #expect(first - Double(second) < 0.02)
        }
    }

    @Test func itDrawsAtOnceAndStopsAtTheEnd() throws {
        let playing = track(duration: 12)
        let beat = try #require(PlayerBeat(playing, pixels: 800))
        let now = playing.measuredAt.addingTimeInterval(1)
        let dates = Array(beat.dates(from: now))
        let first = try #require(dates.first)
        #expect(first <= now)
        #expect(dates.count < 24)
        let last = try #require(dates.last)
        #expect(playing.position(at: last) == 12)
    }
}

@Suite struct PlayerLayoutTests {
    private let layout = PlayerLayout(notchHeight: 32)

    @Test func whatIsHeardIsSquare() {
        #expect(layout.cover(for: .music, ratio: 1.8) == CGSize(width: 188, height: 188))
        #expect(layout.cover(for: .podcast, ratio: nil) == CGSize(width: 188, height: 188))
    }

    @Test func whatIsSeenKeepsItsShape() {
        for ratio in [9.0 / 16, 1, 4.0 / 3, 16.0 / 9, 2.35] {
            let size = layout.cover(for: .video, ratio: ratio)
            #expect(abs(size.width / size.height - ratio) < 0.02)
            #expect(size.height <= layout.height)
        }
        #expect(layout.cover(for: .video, ratio: nil).width > layout.height)
    }

    /// The narrowest place is the one beside a wide video.
    @Test func theControlsAlwaysFitBesideTheCover() {
        let everything = TransportSides(track(kind: .video, commands: [.toggle, .next, .previous, .skip]), canSkip: true)
        for height in [24.0, 32, 38] {
            for ratio in [0.1, 1, 16.0 / 9, 2.4, 10] {
                let cover = PlayerLayout(notchHeight: height).cover(for: .video, ratio: ratio)
                #expect(NotchLayout.panelWidth - NTheme.Space.inset * 2 - PlayerLayout.gap - cover.width >= everything.width)
            }
        }
    }

    @Test func aTallNotchDoesNotPushTheCoverOut() {
        for height in [24.0, 32, 38] {
            let layout = PlayerLayout(notchHeight: height)
            #expect(max(height, 30) + NTheme.Space.xs + PlayerLayout.top + layout.height + PlayerLayout.bottom <= NotchLayout.size(for: .player).height)
        }
    }
}

@Suite struct PlayerWordsTests {
    @Test func theAlbumIsSaidOnlyWhenItAddsSomething() {
        var playing = track()
        #expect(playing.byline == "The Paper Moons · City Lights")
        playing.album = playing.title
        #expect(playing.byline == "The Paper Moons")
        playing.kind = .video
        playing.album = "Channel"
        #expect(playing.byline == "The Paper Moons")
        playing.artist = ""
        #expect(playing.byline.isEmpty)
    }

    @MainActor @Test func aPageWithoutATitleIsCalledByItsApp() {
        var playing = track()
        playing.title = ""
        #expect(playing.shownTitle == "App")
        #expect(TrackNotice.peek(for: playing, id: UUID()).title == "App")
    }

    @Test func theKeysOfTheKeyboard() {
        #expect(PlayerKey(.space, isCommand: false, isRepeat: false) == .toggle)
        #expect(PlayerKey(.space, isCommand: false, isRepeat: true) == nil)
        #expect(PlayerKey(.leftArrow, isCommand: false, isRepeat: true) == .skip(-15))
        #expect(PlayerKey(.rightArrow, isCommand: false, isRepeat: false) == .skip(15))
        #expect(PlayerKey(.leftArrow, isCommand: true, isRepeat: false) == .change(-1))
        #expect(PlayerKey(.rightArrow, isCommand: true, isRepeat: false) == .change(1))
        #expect(PlayerKey(.upArrow, isCommand: false, isRepeat: false) == nil)
    }

    @Test func fifteenSecondsAreForWhatIsTalkedOrWatched() {
        let song = TransportSides(track(), canSkip: true)
        #expect(song.hasTracks && !song.hasSkips)
        let podcast = TransportSides(track(kind: .podcast), canSkip: true)
        #expect(podcast.hasTracks && podcast.hasSkips)
        let video = TransportSides(track(kind: .video, commands: [.toggle, .seek]), canSkip: true)
        #expect(!video.hasTracks && video.hasSkips)
        // A page that only says what it plays.
        let page = TransportSides(track(commands: [.toggle, .seek]), canSkip: true)
        #expect(page.hasSkips)
        #expect(!TransportSides(track(kind: .video, commands: [.toggle]), canSkip: false).hasSkips)
    }
}
