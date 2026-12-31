import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMedia

/// A way to follow what plays that says what the test says.
private final class FakeSource: MediaSource {
    enum Word: Sendable { case playing(NowPlaying?), end }

    let words = MutexBox<AsyncStream<Word>.Continuation?>(nil)
    let commands = MutexBox<[MediaCommand]>([])
    let answers: @Sendable (MediaCommand) async -> Bool

    init(answers: @escaping @Sendable (MediaCommand) async -> Bool = { _ in true }) { self.answers = answers }

    var isFollowed: Bool { words.withLock { $0 != nil } }

    func say(_ playing: NowPlaying?) { _ = words.withLock { $0?.yield(.playing(playing)) } }
    func end() { _ = words.withLock { $0?.yield(.end) } }

    func follow(_ report: @escaping @Sendable (NowPlaying?) async -> Void) async {
        let (stream, continuation) = AsyncStream.makeStream(of: Word.self)
        words.withLock { $0 = continuation }
        for await word in stream {
            guard case .playing(let playing) = word else { break }
            await report(playing)
        }
        words.withLock { $0 = nil }
    }

    func perform(_ command: MediaCommand, in app: String) async -> Bool {
        commands.withLock { $0.append(command) }
        return await answers(command)
    }
}

/// A Mac with Music and Spotify in it, and what was done with it.
private final class FakeMac: Sendable {
    struct State {
        var running: Set<String> = ["com.apple.Music", "com.spotify.client"]
        var permission = AutomationPermission.undecided
        /// What the person will answer when macOS asks.
        var choice = AutomationPermission.granted
        var asked = 0
        var opened: [String] = []
        var scripts: [String] = []
        var details = "stopped"
    }

    let state = MutexBox(State())
    private let announcements = ChangeBroadcaster<PlayerEvent>()

    func announce(_ player: ScriptablePlayer, _ info: [String: any Sendable]) {
        if let news = PlayerAnnouncement(player, info) { announcements.send(.announced(news)) }
    }

    func end(_ player: ScriptablePlayer) { announcements.send(.ended(player)) }

    var system: MediaSystem {
        MediaSystem(
            ownID: "app.nocthly.Nocthly",
            name: { ["com.apple.Music": "Música", "com.spotify.client": "Spotify", "org.videolan.vlc": "VLC"][$0] },
            isRunning: { id in self.state.withLock { $0.running.contains(id) } },
            open: { id in self.state.withLock { $0.opened.append(id) } },
            events: { self.announcements.stream() },
            permission: { _, asks in
                self.state.withLock {
                    guard $0.permission == .undecided, asks else { return $0.permission }
                    $0.asked += 1
                    $0.permission = $0.choice
                    return $0.permission
                }
            },
            run: { script in
                self.state.withLock {
                    $0.scripts.append(script)
                    guard $0.permission == .granted else { return .denied }
                    return .text(script == PlayerScript.musicCover ? "4B6F, «data PNGf89504E47»" : script.contains("nAnswer") ? $0.details : "")
                }
            },
            picture: { _ in picture(60, 60) }
        )
    }

    /// The scripts that were run, but for those that only ask.
    var orders: [String] { state.withLock { $0.scripts.filter { !$0.contains("nAnswer") && $0 != PlayerScript.musicCover } } }
}

/// The service, with everything around it in the hands of the test.
private struct Bench {
    let mac = FakeMac()
    let adapter: FakeSource?
    let service: NowPlayingService
    let settings = MutexBox(AppSettings())
    let changes = ChangeBroadcaster<AppSettings>()

    /// - Parameter patience: how long a command that nobody answers shows. Long, or a busy machine misses it.
    init(adapter: FakeSource?, isEnabled: Bool = true, patience: TimeInterval = 60) {
        self.adapter = adapter
        settings.withLock { $0.player.isEnabled = isEnabled }
        var limits = NowPlayingService.Limits()
        limits.playing.gap = 0.05
        limits.playing.patience = patience
        limits.silence = .milliseconds(50)
        limits.scripted = ScriptedSource.Limits(settling: .milliseconds(10), cover: .milliseconds(1))
        service = NowPlayingService(
            adapter: adapter, system: mac.system, limits: limits,
            settings: { [settings] in settings.withLock { $0 } }, updates: { [changes] in changes.stream() }
        )
    }

    func setEnabled(_ isEnabled: Bool) {
        let new = settings.withLock {
            $0.player.isEnabled = isEnabled
            return $0
        }
        changes.send(new)
    }

    /// What anybody who looks now sees.
    var shown: NowPlaying? {
        get async {
            var all = service.nowPlaying().makeAsyncIterator()
            return await all.next() ?? nil
        }
    }

    var state: MediaSourceState? {
        get async {
            var all = service.state().makeAsyncIterator()
            return await all.next()
        }
    }
}

private let playingMusic: [String: any Sendable] = ["Player State": "Playing", "Name": "Night Drive", "Artist": "The Paper Moons", "Total Time": 214_000]
private let playingSpotify: [String: any Sendable] = [
    "Player State": "Playing", "Name": "Harbour", "Artist": "Low Tide", "Duration": 187_500, "Playback Position": 12.5, "Track ID": "spotify:track:1",
]

@Suite(.timeLimit(.minutes(1))) struct NowPlayingServiceTests {
    @Test func nothingRunsWhileThePlayerIsOff() async {
        let bench = Bench(adapter: FakeSource(), isEnabled: false)
        await bench.service.start()
        #expect(await bench.state == .off)
        #expect(bench.adapter?.isFollowed == false)

        bench.setEnabled(true)
        await eventually { bench.adapter?.isFollowed == true }
        #expect(await bench.state == .everyApp)
        bench.adapter?.say(song(measured: Date()))
        await eventually { await bench.shown?.title == "Night Drive" }

        bench.setEnabled(false)
        await eventually { await bench.state == .off }
        #expect(bench.adapter?.isFollowed == false)
        #expect(await bench.shown == nil)

        bench.setEnabled(true)
        await eventually { bench.adapter?.isFollowed == true }
        await bench.service.stop()
        #expect(bench.adapter?.isFollowed == false)
        #expect(await bench.state == .off)
    }

    @Test func aCommandIsSeenBeforeItIsDone() async {
        let gate = AsyncStream.makeStream(of: Void.self)
        let bench = Bench(adapter: FakeSource { _ in
            for await _ in gate.stream { break }
            return false
        })
        await bench.service.start()
        await eventually { bench.adapter?.isFollowed == true }
        bench.adapter?.say(song(measured: Date()))
        await eventually { await bench.shown?.isPlaying == true }

        let sending = Task { await bench.service.send(.toggle) }
        await eventually { await bench.shown?.isPlaying == false }
        // The app refuses.
        gate.continuation.yield()
        await sending.value
        #expect(await bench.shown?.isPlaying == true)
        #expect(bench.adapter?.commands.withLock { $0 } == [.pause])
        await bench.service.stop()
    }

    @Test func aCommandNobodyFollowsGoesBackByItself() async {
        let bench = Bench(adapter: FakeSource(), patience: 1)
        await bench.service.start()
        await eventually { bench.adapter?.isFollowed == true }
        bench.adapter?.say(song(measured: Date()))
        await eventually { await bench.shown != nil }
        let asked = Date()
        await bench.service.send(.pause)
        let isPlaying = await bench.shown?.isPlaying
        // On a busy machine it may be over before anybody looks.
        #expect(isPlaying == false || Date().timeIntervalSince(asked) >= 1)
        await eventually { await bench.shown?.isPlaying == true }
        await bench.service.stop()
    }

    @Test func ofSeveralPlacesInARowOnlyTheLastIsAskedFor() async {
        let gate = AsyncStream.makeStream(of: Void.self)
        let bench = Bench(adapter: FakeSource { command in
            if command == .next { for await _ in gate.stream { break } }
            return true
        })
        await bench.service.start()
        await eventually { bench.adapter?.isFollowed == true }
        bench.adapter?.say(song(measured: Date()))
        await eventually { await bench.shown != nil }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await bench.service.send(.next) }
            await eventually { bench.adapter?.commands.withLock { $0 } == [.next] }
            for place in [10.0, 20, 30] {
                group.addTask { await bench.service.send(.seek(place)) }
                await eventually { await bench.shown.map { abs($0.elapsed - place) < 0.01 } == true }
            }
            gate.continuation.yield()
        }
        #expect(bench.adapter?.commands.withLock { $0 } == [.next, .seek(30)])
        await bench.service.stop()
    }

    @Test func aButtonThatDoesNotExistDoesNothing() async {
        let bench = Bench(adapter: FakeSource())
        await bench.service.start()
        await eventually { bench.adapter?.isFollowed == true }
        bench.adapter?.say(song(measured: Date(), commands: [.toggle, .play, .pause]))
        await eventually { await bench.shown != nil }
        await bench.service.send(.next)
        #expect(bench.adapter?.commands.withLock { $0 } == [])
        await bench.service.stop()
    }

    @Test func playsAgainWhatPlayedLast() async {
        let bench = Bench(adapter: FakeSource())
        await bench.service.start()
        await eventually { bench.adapter?.isFollowed == true }
        await bench.service.send(.toggle)
        #expect(bench.mac.state.withLock { $0.opened } == [])

        bench.adapter?.say(song(in: "com.apple.Music", measured: Date()))
        await eventually { await bench.shown != nil }
        bench.adapter?.say(nil)
        await eventually { await bench.shown == nil }
        await bench.service.send(.toggle)
        #expect(bench.adapter?.commands.withLock { $0 } == [.play])

        bench.mac.state.withLock { $0.running = [] }
        await bench.service.send(.play)
        #expect(bench.adapter?.commands.withLock { $0 } == [.play])
        #expect(bench.mac.state.withLock { $0.opened } == ["com.apple.Music"])
        await bench.service.stop()
    }

    @Test func offersThePlayersThatAreInstalled() async {
        let players = await Bench(adapter: nil).service.players()
        #expect(players.map(\.id) == ["com.apple.Music", "com.spotify.client", "org.videolan.vlc"])
        #expect(players.first?.name == "Música")
    }
}

/// Without the adapter.
@Suite(.timeLimit(.minutes(1))) struct FallbackTests {
    @Test func takesOverWhenTheAdapterEnds() async {
        let bench = Bench(adapter: FakeSource())
        await bench.service.start()
        await eventually { bench.adapter?.isFollowed == true }
        bench.adapter?.end()
        await eventually { await bench.state == .someApps }
        bench.mac.announce(.spotify, playingSpotify)
        await eventually { await bench.shown?.title == "Harbour" }
        await bench.service.stop()
    }

    @Test func takesOverWhenTheAdapterIsSilentAboutWhatPlays() async {
        let bench = Bench(adapter: FakeSource())
        await bench.service.start()
        await eventually { bench.adapter?.isFollowed == true }
        bench.adapter?.say(nil)
        await eventually {
            bench.mac.announce(.music, playingMusic)
            return await bench.state == .someApps
        }
        // What was announced meanwhile is not lost.
        await eventually { await bench.shown?.title == "Night Drive" }
        #expect(bench.adapter?.isFollowed == false)
        await bench.service.stop()
    }

    @Test func trustsAnAdapterThatSpoke() async throws {
        let bench = Bench(adapter: FakeSource())
        await bench.service.start()
        await eventually { bench.adapter?.isFollowed == true }
        bench.adapter?.say(song(measured: Date()))
        await eventually { await bench.shown != nil }
        bench.adapter?.say(nil)
        await eventually { await bench.shown == nil }
        for _ in 0..<5 {
            bench.mac.announce(.music, playingMusic)
            try await Task.sleep(for: .milliseconds(40))
        }
        #expect(await bench.state == .everyApp)
        await bench.service.stop()
    }

    @Test func asksForPermissionOnlyWhenAButtonIsPressed() async {
        let bench = Bench(adapter: nil)
        bench.mac.state.withLock {
            $0.details = ["playing", "61500", "1", "all", "4B6F", "Night Drive", "The Paper Moons", "City Lights", "214200", ""].joined(separator: "\u{1F}")
        }
        await bench.service.start()
        await eventually {
            bench.mac.announce(.music, playingMusic)
            return await bench.shown != nil
        }
        try? await Task.sleep(for: .milliseconds(100))
        #expect(bench.mac.state.withLock { $0.asked } == 0)
        #expect(bench.mac.state.withLock { $0.scripts } == [])

        await bench.service.send(.next)
        #expect(bench.mac.state.withLock { $0.asked } == 1)
        #expect(bench.mac.orders.count == 1)
        #expect(bench.mac.orders.first?.contains("next track") == true)
        // And now the player can be asked for the rest.
        await eventually { await bench.shown?.artwork != nil }
        let playing = await bench.shown
        #expect(playing?.duration == 214.2)
        #expect(playing?.isShuffled == true)
        #expect(await bench.state == .someApps)
        await bench.service.stop()
    }

    @Test func saysWhichAppItMayNotControl() async {
        let bench = Bench(adapter: nil)
        bench.mac.state.withLock { $0.choice = .denied }
        await bench.service.start()
        await eventually {
            bench.mac.announce(.music, playingMusic)
            return await bench.shown != nil
        }
        await bench.service.send(.pause)
        #expect(await bench.shown?.isPlaying == true)
        await eventually { await bench.state == .denied(app: "Música") }
        #expect(await bench.shown?.commands == [])

        // Allowed in System Settings. Looking again is enough to notice.
        bench.mac.state.withLock { $0.permission = .granted }
        await eventually { await bench.state == .someApps }
        await eventually { await bench.shown?.commands.contains(.pause) == true }
        await bench.service.stop()
    }

    @Test func aPlayerThatWasClosedPlaysNothing() async {
        let bench = Bench(adapter: nil)
        await bench.service.start()
        await eventually {
            bench.mac.announce(.spotify, playingSpotify)
            return await bench.shown != nil
        }
        bench.mac.end(.spotify)
        await eventually { await bench.shown == nil }
        await bench.service.stop()
    }
}
