import Foundation
import NocthlyCore
import NocthlyDemo
@testable import NocthlyDesign
@testable import PlayerFeature
import Testing

@MainActor
@Suite struct PlayerModelTests {
    /// Remembers which apps were asked for.
    private final class Media: MediaService {
        let demo: DemoMedia
        private let apps = MutexBox<[String]>([])

        var opened: [String] { apps.withLock { $0 } }
        var sent: [MediaCommand] { demo.sent.withLock { $0 } }

        init(_ playing: NowPlaying?) { demo = DemoMedia(playing) }

        func nowPlaying() -> AsyncStream<NowPlaying?> { demo.nowPlaying() }
        func state() -> AsyncStream<MediaSourceState> { demo.state() }
        func send(_ command: MediaCommand) async { demo.send(command) }
        func players() async -> [MediaPlayerApp] { demo.players() }
        @MainActor func openApp(_ id: String) { apps.withLock { $0.append(id) } }
    }

    private struct Setup {
        let model: PlayerModel
        let media: Media
        let notch: NotchModel
        let memory: PlayerMemory
        let settings: SettingsStore
    }

    private static func setup(
        _ playing: NowPlaying? = nil, last: NowPlaying? = nil, patience: PlayerModel.Patience = .init(cover: .milliseconds(30), resuming: .milliseconds(40))
    ) -> Setup {
        var services = AppServices.demo()
        let media = Media(playing), notch = NotchModel(), memory = PlayerMemory(), settings = SettingsStore(fileURL: nil)
        services.media = media
        if let last { memory.remember(last) }
        notch.send(.open(.player))
        let covers = CoverStore(decode: { data in
            // The first byte stands for how long the picture takes, in milliseconds.
            try? await Task.sleep(for: .milliseconds(Int(data.first ?? 0)))
            return CoverArt(image: nil, small: nil, colors: CoverColors(pixels: [data.last ?? 0, 0, 200, 255]))
        }, sleeve: { _ in CoverColors(pixels: []) })
        let model = PlayerModel(services: services, notch: notch, settings: settings, memory: memory, covers: covers, patience: patience)
        return Setup(model: model, media: media, notch: notch, memory: memory, settings: settings)
    }

    private static func song(_ id: String, app: String = "music", cover: [UInt8]? = [0, 10], isPlaying: Bool = true) -> NowPlaying {
        NowPlaying(
            id: id, title: "Song \(id)", artist: "Someone", appID: app, appName: app.capitalized, artwork: cover.map { Data($0) }, duration: 200, elapsed: 40,
            isPlaying: isPlaying, isShuffled: false, repeatMode: .off, commands: [.toggle, .next, .previous, .seek, .shuffle, .repeats]
        )
    }

    private func settle(_ condition: () -> Bool) async {
        for _ in 0..<1000 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    // MARK: From one track to the next

    @Test func theOldTrackStaysUntilTheCoverOfTheNewOneIsReady() async {
        let model = Self.setup().model
        model.take(Self.song("1"))
        await settle { model.track != nil }
        model.take(Self.song("2", cover: [40, 90]))
        #expect(model.track?.playing.id == "1")
        await settle { model.track?.playing.id == "2" }
        #expect(model.track?.playing.id == "2")
        #expect(model.way.step == 1)
    }

    /// The name comes first, and the cover a moment later.
    @Test func aLateCoverIsWaitedForAndShownWithItsTrack() async throws {
        let model = Self.setup(patience: .init(cover: .seconds(60))).model
        model.take(Self.song("1"))
        await settle { model.track != nil }
        model.take(Self.song("2", cover: nil))
        try await Task.sleep(for: .milliseconds(20))
        #expect(model.track?.playing.id == "1")
        model.take(Self.song("2", cover: [0, 200]))
        await settle { model.track?.playing.id == "2" }
        #expect(model.track?.art.colors == CoverColors(pixels: [200, 0, 200, 255]))
    }

    @Test func aTrackWithoutACoverIsNotWaitedForForever() async {
        let model = Self.setup().model
        model.take(Self.song("1"))
        await settle { model.track != nil }
        model.take(Self.song("2", cover: nil))
        await settle { model.track?.playing.id == "2" }
        #expect(model.track?.playing.id == "2")
    }

    @Test func whatHappensWhileTheCoverIsReadIsNotLost() async {
        let model = Self.setup().model
        model.take(Self.song("1"))
        await settle { model.track != nil }
        model.take(Self.song("2", cover: [40, 1]))
        model.take(Self.song("2", cover: [40, 1], isPlaying: false))
        await settle { model.track?.playing.id == "2" }
        #expect(model.playing?.isPlaying == false)
    }

    @Test func aPauseShowsAtOnce() async {
        let model = Self.setup().model
        model.take(Self.song("1"))
        await settle { model.track != nil }
        model.take(Self.song("1", isPlaying: false))
        #expect(model.playing?.isPlaying == false)
    }

    @Test func aFastPersonOnlySeesTheLastOne() async throws {
        let model = Self.setup().model
        model.take(Self.song("1"))
        await settle { model.track != nil }
        model.take(Self.song("2", cover: [30, 1]))
        model.take(Self.song("3", cover: [1, 1]))
        await settle { model.track?.playing.id == "3" }
        try await Task.sleep(for: .milliseconds(60))
        #expect(model.track?.playing.id == "3")
    }

    @Test func theCoversMoveTheWayThatWasAskedFor() async {
        let setup = Self.setup(), model = setup.model
        model.take(Self.song("2"))
        await settle { model.track != nil }
        model.change(by: -1)
        #expect(model.push.step == -1)
        model.take(Self.song("1"))
        await settle { model.track?.playing.id == "1" }
        #expect(model.way.step == -1)
        // By itself it goes on, and it was asked for only once.
        model.take(Self.song("2", cover: [0, 3]))
        await settle { model.track?.playing.id == "2" }
        #expect(model.way.step == 1)
        // Another app has nothing to do with this one.
        model.take(Self.song("9", app: "browser", cover: [0, 4]))
        await settle { model.track?.playing.id == "9" }
        #expect(model.way.step == 0)
    }

    // MARK: Commands

    @Test func onlyWhatTheAppAcceptsIsSent() async {
        let setup = Self.setup(), model = setup.model
        var playing = Self.song("1")
        playing.commands = [.pause]
        model.take(playing)
        await settle { model.track != nil }
        model.toggle()
        model.change(by: 1)
        model.skip(15)
        model.seek(to: 10, in: "1")
        model.toggleShuffle()
        model.turnRepeat()
        await settle { !setup.media.sent.isEmpty }
        try? await Task.sleep(for: .milliseconds(20))
        #expect(setup.media.sent == [.pause])
        // Paused, there is nothing it accepts.
        playing.isPlaying = false
        model.take(playing)
        #expect(!model.canToggle)
    }

    @Test func fifteenSecondsBecomeAPlaceWhenTheAppOnlyTakesPlaces() async throws {
        let setup = Self.setup(), model = setup.model
        model.take(Self.song("1", isPlaying: false))
        await settle { model.track != nil }
        model.skip(-15)
        #expect(model.playing?.elapsed == 25)
        model.skip(-60)
        #expect(model.playing?.elapsed == 0)
        await settle { setup.media.sent.count == 2 }
        #expect(setup.media.sent == [.seek(25), .seek(0)])
    }

    @Test func draggingShowsTheNewPlaceBeforeTheAppAnswers() async {
        let model = Self.setup().model
        model.take(Self.song("1", isPlaying: false))
        await settle { model.track != nil }
        model.seek(to: 500, in: "1")
        #expect(model.playing?.elapsed == 200)
    }

    @Test func aPlacePickedInATrackIsNotUsedInTheNext() async throws {
        let setup = Self.setup(), model = setup.model
        model.take(Self.song("1", isPlaying: false))
        await settle { model.track != nil }
        // It changed while the bar was held, first without a sign of it on the screen.
        model.take(Self.song("2", cover: [40, 90], isPlaying: false))
        #expect(model.track?.playing.id == "1")
        model.seek(to: 150, in: "1")
        await settle { model.track?.playing.id == "2" }
        model.seek(to: 150, in: "1")
        try await Task.sleep(for: .milliseconds(20))
        #expect(model.playing?.elapsed == 40)
        #expect(setup.media.sent.isEmpty)
    }

    @Test func repeatGoesAroundLikeEveryPlayer() async {
        let setup = Self.setup(), model = setup.model
        var playing = Self.song("1")
        for mode in [NowPlaying.RepeatMode.off, .all, .one] {
            playing.repeatMode = mode
            model.take(playing)
            await settle { model.track?.playing.repeatMode == mode }
            model.turnRepeat()
        }
        await settle { setup.media.sent.count == 3 }
        #expect(setup.media.sent == [.setRepeat(.all), .setRepeat(.one), .setRepeat(.off)])
    }

    @Test func theCoverLeadsToTheAppAndThePanelGetsOutOfTheWay() async {
        let setup = Self.setup()
        setup.model.open("music")
        #expect(setup.media.opened == ["music"])
        #expect(!setup.notch.state.isExpanded)
        // Pinned, it stays.
        setup.notch.send(.open(.player))
        setup.notch.isPinned = true
        setup.model.open("music")
        #expect(setup.notch.state.isExpanded)
    }

    // MARK: Nothing playing

    @Test func theLastTrackStaysWhenTheMusicEnds() async {
        let model = Self.setup().model
        model.take(Self.song("1"))
        await settle { model.track != nil }
        model.take(nil)
        #expect(model.isOver)
        #expect(model.playing == nil)
        #expect(model.track?.playing.id == "1")
    }

    @Test func openedLaterItRemembersWhatPlayed() async {
        let model = Self.setup(last: Self.song("7")).model
        #expect(!model.hasAnswer)
        model.take(nil)
        await settle { model.track != nil }
        #expect(model.track?.playing.id == "7")
        #expect(model.isOver)
    }

    @Test func withoutAnythingToRememberItSaysSo() {
        let model = Self.setup().model
        model.take(nil)
        #expect(model.hasAnswer)
        #expect(model.track == nil)
    }

    @Test func playingAgainOpensAnAppThatDoesNotAnswer() async {
        let setup = Self.setup(last: Self.song("7")), model = setup.model
        model.take(nil)
        await settle { model.track != nil }
        model.resume()
        #expect(model.isResuming)
        await settle { !model.isResuming }
        #expect(setup.media.sent == [.play])
        #expect(setup.media.opened == ["music"])
    }

    @Test func playingAgainLeavesAnAppThatAnswersAlone() async throws {
        let setup = Self.setup(last: Self.song("7")), model = setup.model
        model.take(nil)
        await settle { model.track != nil }
        model.resume()
        model.take(Self.song("7"))
        #expect(!model.isResuming)
        try await Task.sleep(for: .milliseconds(80))
        #expect(setup.media.opened.isEmpty)
        #expect(model.playing != nil)
    }

    // MARK: What gets in the way

    @Test func aPermissionThatIsMissingOnlyMattersForItsApp() async {
        var services = AppServices.demo()
        services.media = DemoMedia(nil, state: .denied(app: "Music"))
        let model = PlayerModel(services: services, notch: NotchModel(), settings: SettingsStore(fileURL: nil), memory: PlayerMemory())
        let following = Task { await model.followSource() }
        await settle { model.source != nil }
        #expect(model.isDenied && model.isBlocked)
        model.take(Self.song("1"))
        await settle { model.track != nil }
        #expect(model.isDenied)
        model.take(Self.song("2", app: "browser"))
        await settle { model.track?.playing.id == "2" }
        #expect(!model.isDenied)
        following.cancel()
    }

    @Test func turnedOffItOffersToTurnOn() {
        let setup = Self.setup()
        setup.settings.settings.player.isEnabled = false
        #expect(setup.model.isOff)
        setup.model.turnOn()
        #expect(!setup.model.isOff)
    }

    @Test func everySceneHasItsOwnName() {
        let names = PlayerScenes.all().map(\.name)
        #expect(Set(names).count == names.count)
        #expect(names.allSatisfy { $0.hasPrefix("player-") })
    }
}
