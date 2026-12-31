import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMedia

private func reader(names: [String: String] = [:]) -> AdapterReader {
    AdapterReader(ownID: "app.nocthly.Nocthly") { names[$0] }
}

/// What the player shows after these lines.
private func playing(_ lines: Data..., at now: Date = start) -> NowPlaying? {
    var feed = AdapterFeed(), reader = reader(), playing: NowPlaying?
    for line in lines where feed.read(line, at: now) { playing = reader.playing(feed.reading) }
    return playing
}

@Suite struct AdapterFeedTests {
    @Test func readsTheLineOfARealMac() throws {
        let playing = try #require(playing(try fixture("music-paused-real-names-changed")[0]))
        #expect(playing.title == "Night Drive")
        #expect(playing.artist == "The Paper Moons")
        #expect(playing.album == "City Lights (deluxe version)")
        #expect(playing.appID == "com.apple.Music")
        #expect(playing.kind == .music)
        #expect(playing.duration == 86.987)
        #expect(playing.elapsed == 26.375)
        #expect(!playing.isPlaying)
        #expect(playing.repeatMode == .all)
        #expect(playing.isShuffled == false)
        #expect(playing.artwork != nil)
        #expect(playing.position(at: start + 1_000) == 26.375)
    }

    @Test func nothingPlays() throws {
        var feed = AdapterFeed()
        let line = try fixture("nothing")[0]
        #expect(feed.read(line, at: start) == true)
        #expect(feed.reading == nil)
    }

    @Test func followsTwoSongs() throws {
        let lines = try fixture("music-two-songs-from-source")
        var feed = AdapterFeed(), reader = reader()
        func after(_ line: Int, at seconds: TimeInterval) -> NowPlaying? {
            #expect(feed.read(lines[line], at: start + seconds) == true)
            return reader.playing(feed.reading)
        }
        #expect(after(0, at: 0) == nil)
        #expect(after(1, at: 0.1)?.position(at: start + 10) == 10)
        #expect(after(2, at: 0.2)?.commands == [.toggle, .play, .pause, .next, .previous, .seek, .skip, .shuffle, .repeats])
        #expect(after(3, at: 0.4)?.artwork != nil)

        // Paused says so before it says where. It stays where it was at that moment.
        let paused = after(4, at: 60)
        #expect(paused?.isPlaying == false)
        #expect(paused?.position(at: start + 80) == 60)
        #expect(after(5, at: 60.1)?.position(at: start + 80) == 60)

        // Half a minute later it goes on from there, not from half a minute ahead.
        #expect(after(6, at: 90)?.position(at: start + 91) == 61)
        #expect(after(7, at: 90.1)?.position(at: start + 91) == 61)

        #expect(after(8, at: 244) == nil)
        let next = after(9, at: 244.2)
        #expect(next?.title == "Glass Rivers")
        #expect(next?.artwork == nil)
        #expect(next?.duration == 187.5)
        #expect(after(10, at: 244.6)?.artwork != nil)
        #expect(after(11, at: 245)?.artwork == nil)
    }

    @Test func aChangeBeforeAnythingWholeIsIgnored() {
        var feed = AdapterFeed()
        #expect(feed.read(line(#"{"playing":true}"#, diff: true), at: start) == false)
        #expect(feed.reading == nil)
        #expect(feed.read(line("{}"), at: start) == true)
        #expect(feed.read(line(#"{"playing":true}"#, diff: true), at: start) == false)
    }

    @Test func whatItDoesNotKnowIsNoProblem() {
        let playing = playing(
            Data("Something a library wrote".utf8),
            Data(#"{"type":"greeting","diff":false,"payload":{}}"#.utf8),
            line(#"{"title":" Night Drive ","playing":1,"bundleIdentifier":"com.apple.Music","mood":{"a":[1,null]},"duration":null}"#),
            Data("Something else".utf8),
            line(#"{"artist":"The Paper Moons","somethingNew":true}"#, diff: true)
        )
        #expect(playing?.title == "Night Drive")
        #expect(playing?.artist == "The Paper Moons")
        #expect(playing?.isPlaying == true)
        #expect(playing?.duration == nil)
    }

    @Test func aLostLineStopsTheChangesUntilTheNextWholeOne() {
        var feed = AdapterFeed()
        let first = line(#"{"title":"One","playing":true,"bundleIdentifier":"com.apple.Music"}"#)
        #expect(feed.read(first, at: start) == true)
        // The line of the next song, cut in the middle of its cover.
        #expect(feed.read(Data(line(#"{"title":"Two","playing":true,"artworkData":"AAAA"}"#).prefix(60)), at: start) == false)
        #expect(feed.read(line(#"{"album":"Of the second one"}"#, diff: true), at: start) == false)
        #expect(feed.reading?.values["album"] == nil)
        #expect(feed.read(line(#"{"title":"Three","playing":true,"bundleIdentifier":"com.apple.Music"}"#), at: start) == true)
        #expect(feed.read(line(#"{"album":"Of the third one"}"#, diff: true), at: start) == true)
        #expect(feed.reading?.values["album"] == "Of the third one")
    }

    @Test func nullTakesAValueAway() {
        let whole = line(#"{"title":"One","artist":"Somebody","durationMicros":9000000,"playing":true,"bundleIdentifier":"com.apple.Music"}"#)
        let playing = playing(whole, line(#"{"artist":null,"durationMicros":null}"#, diff: true))
        #expect(playing?.artist == "")
        #expect(playing?.duration == nil)
    }

    @Test func aClockAheadDoesNotMoveTheSong() {
        let playing = playing(line(#"{"title":"One","playing":true,"bundleIdentifier":"com.apple.Music","elapsedTimeMicros":5000000,"timestampEpochMicros":1757541999000000}"#))
        #expect(playing?.position(at: start + 1) == 6)
    }
}

@Suite struct AdapterReaderTests {
    @Test func aVideoInSafari() throws {
        var feed = AdapterFeed(), reader = reader(names: ["com.apple.Safari": "Safari"])
        let line = try fixture("safari-video-from-source")[0]
        #expect(feed.read(line, at: start) == true)
        let shown = reader.playing(feed.reading)
        let playing = try #require(shown)
        #expect(playing.appID == "com.apple.Safari")
        #expect(playing.appName == "Safari")
        #expect(playing.kind == .video)
        #expect(playing.rate == 1.5)
        #expect(playing.position(at: start + 10) == 327.4)
        #expect(playing.commands == [.toggle, .play, .pause, .seek, .skip])
        #expect(playing.isShuffled == nil)
        #expect(playing.repeatMode == nil)
    }

    @Test func aLiveStreamInChrome() throws {
        let playing = try #require(playing(try fixture("chrome-live-from-source")[0]))
        #expect(playing.kind == .video)
        #expect(playing.duration == nil)
        #expect(playing.commands == [.toggle, .play, .pause])
        #expect(playing.appName == "Chrome")
    }

    @Test(arguments: [
        #""bundleIdentifier":"app.nocthly.Nocthly""#, #""bundleIdentifier":"com.apple.systemsoundserverd""#, #""processIdentifier":3"#,
    ])
    func leavesOut(app: String) {
        #expect(playing(line("{\"title\":\"A sound\",\"playing\":true,\(app)}")) == nil)
    }

    @Test func aTitleIsOneLineOfASaneLength() {
        func title(_ text: String) -> String? {
            let payload = ["title": text, "bundleIdentifier": "com.apple.Music"]
            return (try? JSONEncoder().encode(payload)).flatMap { playing(line(String(decoding: $0, as: UTF8.self)))?.title }
        }
        #expect(title("Night\nDrive\u{2028}now") == "Night Drive now")
        // It would write the rest of the line backwards.
        #expect(title("Night \u{202E}evirD\u{202C}\u{200B}") == "Night evirD")
        #expect(title(String(repeating: "x", count: 90_000))?.count == 500)
        #expect(title("\u{202E}\u{0}") == nil)
        for whole in ["نمی‌خواهم", "👨‍👩‍👧", "🏴󠁧󠁢󠁳󠁣󠁴󠁿", "Beyoncé", "夜に駆ける"] { #expect(title(whole) == whole) }
    }

    @Test func somethingWithoutATitleIsNothing() {
        #expect(playing(line(#"{"title":"  ","playing":true,"bundleIdentifier":"com.apple.Music"}"#)) == nil)
    }

    @Test func aBrowserThatWaitsForTheNetworkStandsStill() {
        func rate(_ app: String, isPlaying: Bool) -> Double? {
            playing(line("{\"title\":\"One\",\"playing\":\(isPlaying),\"playbackRate\":0,\"bundleIdentifier\":\"\(app)\"}"))?.rate
        }
        #expect(rate("com.google.Chrome", isPlaying: true) == 0)
        #expect(rate("com.google.Chrome", isPlaying: false) == 1)
        // Spotify never says how fast it plays.
        #expect(rate("com.spotify.client", isPlaying: true) == 1)
    }

    /// The first three lines are what a player wrote on a Mac: the pause only changes the speed.
    @Test func aPauseThatOnlyChangesTheSpeedIsAPause() {
        var feed = AdapterFeed()
        func isPlaying(_ payload: String, diff: Bool = true) -> Bool? {
            _ = feed.read(line(payload, diff: diff), at: start)
            return feed.reading?.timeline.isPlaying
        }
        #expect(isPlaying(#"{"title":"One","playing":true,"playbackRate":1,"bundleIdentifier":"org.example.player"}"#, diff: false) == true)
        #expect(isPlaying(#"{"elapsedTimeMicros":5516606,"playbackRate":0}"#) == false)
        #expect(isPlaying(#"{"playbackRate":1}"#) == true)
        // Another app, which never says it.
        #expect(isPlaying(#"{"playbackRate":0,"bundleIdentifier":"com.spotify.client"}"#) == true)
    }

    @Test func theNextVideoKeepsTheShapeUntilItsPictureArrives() {
        var reader = reader()
        func kind(_ payload: String) -> NowPlaying.Kind? {
            var feed = AdapterFeed()
            _ = feed.read(line("{\"playing\":true,\"bundleIdentifier\":\"com.google.Chrome\",\(payload)}"), at: start)
            return reader.playing(feed.reading)?.kind
        }
        let square = "\"artworkData\":\"\(picture(60, 60).base64EncodedString())\"", wide = "\"artworkData\":\"\(picture(160, 90).base64EncodedString())\""
        #expect(kind(#""title":"A""#) == .video)
        #expect(kind("\"title\":\"A\",\(square)") == .music)
        #expect(kind(#""title":"B""#) == .music)
        #expect(kind("\"title\":\"C\",\(wide)") == .video)
        #expect(kind(#""title":"D""#) == .video)
    }
}

@Suite struct AdapterCommandTests {
    @Test func onlyWhatTheAppTakesHasAButton() {
        func kinds(_ accepted: Set<Int>?, isPlaying: Bool = true, hasEnd: Bool = true) -> Set<MediaCommand.Kind> {
            AdapterCommand.kinds(accepted: accepted, isPlaying: isPlaying, hasEnd: hasEnd)
        }
        #expect(kinds([]) == [])
        #expect(kinds([2]) == [.toggle, .play, .pause])
        // A radio that can only be stopped by its own app.
        #expect(kinds([0]) == [.play])
        #expect(kinds([0], isPlaying: false) == [.play, .toggle])
        #expect(kinds([1]) == [.pause, .toggle])
        #expect(kinds([24]) == [.seek, .skip])
        #expect(kinds([24], hasEnd: false) == [])
        #expect(kinds([12, 13, 17, 18]) == [])
        #expect(kinds([4, 5, 25, 26]) == [.next, .previous, .shuffle, .repeats])
        // An app that says nothing about it may take the usual ones.
        #expect(kinds(nil).isSuperset(of: [.toggle, .next, .previous, .seek]))
    }

    @Test func asksForTheStateThePersonWants() {
        #expect(AdapterCommand.arguments(for: .pause, accepted: [0, 1, 2]) == ["send", "1"])
        #expect(AdapterCommand.arguments(for: .play, accepted: [0, 1, 2]) == ["send", "0"])
        #expect(AdapterCommand.arguments(for: .pause, accepted: [2]) == ["send", "2"])
        // Before the app said what it takes. A toggle that arrives late would start what the person paused.
        #expect(AdapterCommand.arguments(for: .pause, accepted: nil) == ["send", "1"])
        #expect(AdapterCommand.arguments(for: .play, accepted: nil) == ["send", "0"])
        #expect(AdapterCommand.arguments(for: .next, accepted: nil) == ["send", "4"])
        #expect(AdapterCommand.arguments(for: .previous, accepted: nil) == ["send", "5"])
        #expect(AdapterCommand.arguments(for: .seek(83.5), accepted: nil) == ["seek", "83500000"])
        #expect(AdapterCommand.arguments(for: .setShuffle(true), accepted: nil) == ["shuffle", "3"])
        #expect(AdapterCommand.arguments(for: .setRepeat(.one), accepted: nil) == ["repeat", "2"])
    }
}

@Suite struct AdapterSourceTests {
    private let limits = AdapterSource.Limits(waits: [.milliseconds(1), .milliseconds(1)], command: .seconds(20))

    private func source(_ program: TestProgram, _ limits: AdapterSource.Limits) -> AdapterSource {
        AdapterSource(AdapterFiles(perl: shell, script: program.script, framework: program.folder), reader: reader(), limits: limits)
    }

    /// Everything that was reported until it ended.
    private func reports(of source: AdapterSource) async -> [String?] {
        let titles = MutexBox<[String?]>([])
        await source.follow { playing in titles.withLock { $0.append(playing?.title) } }
        return titles.withLock { $0 }
    }

    @Test func aFatalErrorIsNotTriedAgain() async throws {
        let program = try TestProgram("echo \"$@\" >> \"$1/calls\"\necho '{\"type\":\"data\",\"diff\":false,\"payload\":{}}'\necho broken >&2\nexit 1")
        defer { program.remove() }
        #expect(await reports(of: source(program, limits)) == [nil, nil])
        #expect(program.read("calls") == "\(program.folder.path) stream --micros\n")
    }

    @Test func oneThatWasKilledStartsAgainAFewTimes() async throws {
        let line = #"{"type":"data","diff":false,"payload":{"title":"One","playing":true,"bundleIdentifier":"com.apple.Music"}}"#
        let program = try TestProgram("echo x >> \"$1/calls\"\necho '\(line)'\nkill -KILL $$")
        defer { program.remove() }
        #expect(await reports(of: source(program, limits)) == ["One", nil, "One", nil, "One", nil])
        #expect(program.read("calls") == "x\nx\nx\n")
    }

    @Test func aMissingProgramEndsAtOnce() async throws {
        let files = AdapterFiles(perl: URL(filePath: "/nowhere/perl"), script: shell, framework: shell)
        #expect(await reports(of: AdapterSource(files, reader: reader(), limits: limits)) == [nil])
    }

    @Test func nothingRunsAfterItWasLetGo() async throws {
        let program = try TestProgram("echo $$ > \"$1/id\"\nexec sleep 600")
        defer { program.remove() }
        let source = source(program, limits)
        let following = Task { await source.follow { _ in } }
        await eventually { isAlive(program.read("id")) }
        following.cancel()
        await following.value
        #expect(!isAlive(program.read("id")))
    }

    @Test func aCommandIsOneProgramAndItsCodeTheAnswer() async throws {
        let program = try TestProgram("shift; echo \"$@\" >> \"$(dirname \"$0\")/calls\"\n[ \"$1\" = seek ]")
        defer { program.remove() }
        let source = source(program, limits)
        #expect(await source.perform(.seek(12), in: "com.apple.Music") == .done)
        #expect(await source.perform(.next, in: "com.apple.Music") == .refused)
        #expect(program.read("calls") == "seek 12000000\nsend 4\n")
    }

    /// Commands have no address: they go to the app that macOS picked, whatever the player was showing.
    @Test func aCommandForAnotherAppIsNotSent() async throws {
        let line = #"{"type":"data","diff":false,"payload":{"title":"A video","playing":true,"bundleIdentifier":"com.google.Chrome"}}"#
        let program = try TestProgram("shift\nif [ \"$1\" = stream ]; then echo '\(line)'; exec sleep 600; fi\necho \"$@\" >> \"$(dirname \"$0\")/calls\"")
        defer { program.remove() }
        let source = source(program, limits), title = MutexBox<String?>(nil)
        let following = Task { await source.follow { playing in title.withLock { $0 = playing?.title } } }
        await eventually { title.withLock { $0 } == "A video" }
        #expect(await source.perform(.next, in: "com.apple.Music") == .refused)
        #expect(await source.perform(.next, in: "com.google.Chrome") == .done)
        following.cancel()
        await following.value
        // Nothing is known any more, so what played last gets it.
        #expect(await source.perform(.play, in: "com.apple.Music") == .done)
        #expect(program.read("calls") == "send 4\nsend 0\n")
    }
}

@Suite struct AdapterFilesTests {
    @Test func findsWhatTheAppCarriesOrNothing() throws {
        let app = FileManager.default.temporaryDirectory.appending(path: "nocthly-media-\(UUID().uuidString)/Test.app", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        func put(_ path: String, _ text: String = "") throws {
            let file = app.appending(path: "Contents").appending(path: path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        func inside(_ app: URL) throws -> AdapterFiles? {
            let bundle = try #require(Bundle(url: app))
            return AdapterFiles.inside(bundle)
        }
        try put("Info.plist", """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict><key>CFBundleIdentifier</key><string>app.nocthly.test</string></dict></plist>
        """)
        try put("Resources/mediaremote-adapter.pl")
        #expect(try inside(app) == nil)

        try put("Frameworks/MediaRemoteAdapter.framework/MediaRemoteAdapter")
        let found = try inside(app)
        let files = try #require(found)
        #expect(files.perl.path == "/usr/bin/perl")
        #expect(files.script.path.hasSuffix("Contents/Resources/mediaremote-adapter.pl"))
        // A path that ends in "/" or is not whole is refused by the script.
        #expect(files.arguments(["get"]).dropFirst().first?.hasSuffix("Contents/Frameworks/MediaRemoteAdapter.framework") == true)
        #expect(files.arguments(["get"]).allSatisfy { $0 == "get" || $0.hasPrefix("/") })
    }
}
