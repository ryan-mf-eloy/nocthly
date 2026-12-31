import Foundation
import NocthlyCore
import NocthlyDemo
import PlayerFeature
import Testing
@testable import NocthlyShell

@MainActor @Suite struct PlayingWatchTests {
    @MainActor private final class Setup {
        let media: DemoMedia
        let notch = NotchModel()
        let settings = SettingsStore(fileURL: nil)
        let memory = PlayerMemory()
        private(set) var isShown = false
        private(set) var tasks: [Task<Void, Never>] = []
        private var watch: PlayingWatch?

        init(_ playing: NowPlaying?, isInCall: Bool = false, afterPause: Duration = .seconds(1), prepare: (Setup) -> Void = { _ in }) {
            media = DemoMedia(playing)
            var services = AppServices.demo()
            services.media = media
            services.meetingControl = DemoMeetingControl(
                live: nil, detected: isInCall ? DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom") : nil
            )
            prepare(self)
            let timing = PlayingWatch.Timing(afterPause: afterPause, settling: .milliseconds(20), afterPanel: 0.6)
            let watch = PlayingWatch(services: services, notch: notch, settings: settings, memory: memory, timing: timing) { [weak self] in
                self?.isShown = $0
            }
            self.watch = watch
            tasks = watch.start()
        }

        func stop() {
            for task in tasks { task.cancel() }
            watch?.stop()
        }

        var notice: Peek? { notch.state.peeks.first(where: \.isTrack) }
    }

    private static func song(_ id: String, isPlaying: Bool = true, kind: NowPlaying.Kind = .music, at elapsed: TimeInterval = 0) -> NowPlaying {
        NowPlaying(
            id: id, kind: kind, title: "Song \(id)", artist: "Someone", appID: "music", appName: "Music", duration: 200, elapsed: elapsed,
            isPlaying: isPlaying
        )
    }

    private func pause(_ milliseconds: Int = 70) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

    // MARK: Beside the closed notch

    @Test func aSongShowsWhileItPlaysAndForAWhileAfterAPause() async throws {
        let setup = Setup(Self.song("1"))
        defer { setup.stop() }
        try await until { setup.isShown }
        setup.media.set(Self.song("1", isPlaying: false))
        await pause(50)
        #expect(setup.isShown)
        try await until { !setup.isShown }
    }

    @Test func goingOnBeforeThatKeepsIt() async throws {
        let setup = Setup(Self.song("1"))
        defer { setup.stop() }
        try await until { setup.isShown }
        setup.media.set(Self.song("1", isPlaying: false))
        await pause(50)
        setup.media.set(Self.song("1"))
        await pause(1_050)
        #expect(setup.isShown)
    }

    @Test func whenItEndsItDoesNotStayLikeAPause() async throws {
        let setup = Setup(Self.song("1"), afterPause: .seconds(600))
        defer { setup.stop() }
        try await until { setup.isShown }
        setup.media.set(nil)
        try await until { !setup.isShown }
    }

    @Test func aSongThatWasPausedYesterdayNeverShows() async throws {
        let setup = Setup(Self.song("1", isPlaying: false))
        defer { setup.stop() }
        // It is what "play again" is about all the same.
        try await until { setup.memory.last?.id == "1" }
        await pause()
        #expect(!setup.isShown)
    }

    @Test func theSettingsAreFollowedAtOnce() async throws {
        let setup = Setup(Self.song("1"))
        defer { setup.stop() }
        try await until { setup.isShown }
        setup.settings.settings.player.showsWhenClosed = false
        try await until { !setup.isShown }
        setup.settings.settings.player.showsWhenClosed = true
        try await until { setup.isShown }
        setup.settings.settings.player.isEnabled = false
        try await until { !setup.isShown }
        #expect(setup.memory.last == nil)
    }

    // MARK: A new track

    @Test func aNewTrackIsAnnounced() async throws {
        let setup = Setup(Self.song("1"))
        defer { setup.stop() }
        try await until { setup.isShown }
        #expect(setup.notice == nil)
        setup.media.set(Self.song("2"))
        try await until { setup.notice != nil }
        let notice = try #require(setup.notice)
        #expect(notice.title == "Song 2")
        #expect(notice.message == "Someone")
        #expect(notice.route == .player)
        #expect(notice.duration == 3)
        // The next one takes its place instead of waiting behind it.
        setup.media.set(Self.song("3"))
        try await until { setup.notice?.title == "Song 3" }
        #expect(setup.notch.state.peeks.count == 1)
    }

    @Test func onlyTheLastOfManyIsAnnounced() async throws {
        let setup = Setup(Self.song("1"))
        defer { setup.stop() }
        try await until { setup.isShown }
        for id in ["2", "3", "4"] { setup.media.set(Self.song(id)) }
        try await until { setup.notice != nil }
        #expect(setup.notice?.title == "Song 4")
    }

    @Test func theSameTrackAgainIsNoNews() async throws {
        let setup = Setup(Self.song("1", isPlaying: false))
        defer { setup.stop() }
        try await until { setup.memory.last != nil }
        setup.media.set(Self.song("1"))
        try await until { setup.isShown }
        await pause()
        #expect(setup.notice == nil)
    }

    /// The service first says that nothing plays, and a moment later what macOS told it.
    @Test func whatPlayedBeforeTheAppStartedIsNoNews() async throws {
        let setup = Setup(nil)
        defer { setup.stop() }
        await pause(20)
        setup.media.set(Self.song("1", at: 90))
        try await until { setup.isShown }
        await pause()
        #expect(setup.notice == nil)
        setup.media.set(Self.song("2"))
        try await until { setup.notice != nil }
    }

    @Test func theFirstSongThatStartsLaterIsNews() async throws {
        let setup = Setup(nil)
        defer { setup.stop() }
        await pause(20)
        var song = Self.song("1")
        // At its start however long a busy machine takes to get to it.
        song.measuredAt = Date().addingTimeInterval(600)
        setup.media.set(song)
        try await until { setup.notice?.title == "Song 1" }
    }

    @Test func aVideoIsAlreadyInFrontOfThePerson() async throws {
        let setup = Setup(Self.song("1"))
        defer { setup.stop() }
        try await until { setup.memory.last != nil }
        setup.media.set(Self.song("2", kind: .video))
        await pause()
        #expect(setup.notice == nil)
    }

    @Test func turnedOffNothingIsAnnounced() async throws {
        let setup = Setup(Self.song("1")) { $0.settings.settings.player.announcesTracks = false }
        defer { setup.stop() }
        try await until { setup.memory.last != nil }
        setup.media.set(Self.song("2"))
        await pause()
        #expect(setup.notice == nil)
    }

    @Test func whatWasAskedForInThePlayerIsNotAnnounced() async throws {
        let setup = Setup(Self.song("1")) { $0.notch.send(.open(.player)) }
        defer { setup.stop() }
        try await until { setup.memory.last != nil }
        setup.media.set(Self.song("2"))
        await pause()
        #expect(setup.notice == nil)
        // Closed right after pressing next: the answer of the app comes a moment later.
        setup.notch.send(.close)
        await pause(20)
        setup.media.set(Self.song("3"))
        await pause()
        #expect(setup.notice == nil)
        await pause(650)
        setup.media.set(Self.song("4"))
        try await until { setup.notice != nil }
    }

    @Test(arguments: [LiveActivity.meeting(id: UUID(), startedAt: .now), .recording(startedAt: .now)])
    func nothingMovesDuringAMeetingOrARecording(activity: LiveActivity) async throws {
        let setup = Setup(Self.song("1")) { $0.notch.send(.activities([activity])) }
        defer { setup.stop() }
        try await until { setup.memory.last != nil }
        setup.media.set(Self.song("2"))
        await pause()
        #expect(setup.notice == nil)
    }

    @Test func norDuringACallThatIsNotAssisted() async throws {
        let setup = Setup(Self.song("1"), isInCall: true)
        defer { setup.stop() }
        try await until { setup.memory.last != nil }
        setup.media.set(Self.song("2"))
        await pause()
        #expect(setup.notice == nil)
    }

    @Test func whatNeedsAnAnswerIsNotKeptBehindASong() async throws {
        let setup = Setup(Self.song("1"))
        defer { setup.stop() }
        try await until { setup.memory.last != nil }
        setup.media.set(Self.song("2"))
        try await until { setup.notice != nil }
        setup.notch.send(.show(Peek(symbol: "hand.raised", title: "Approval", duration: nil)))
        try await until { setup.notice == nil }
        #expect(setup.notch.state.notice?.title == "Approval")
        // And while it waits, no song is announced.
        setup.media.set(Self.song("3"))
        await pause()
        #expect(setup.notice == nil)
    }

    @Test func openingThePanelPutsItAway() async throws {
        let setup = Setup(Self.song("1"))
        defer { setup.stop() }
        try await until { setup.memory.last != nil }
        setup.media.set(Self.song("2"))
        try await until { setup.notice != nil }
        setup.notch.send(.open(.home))
        try await until { setup.notice == nil }
    }
}
