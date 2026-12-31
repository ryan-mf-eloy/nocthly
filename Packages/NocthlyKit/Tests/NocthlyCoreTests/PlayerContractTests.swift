import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import NocthlyCore
import Testing

@Suite struct PlayerContractTests {
    private func song(isPlaying: Bool = true, _ commands: Set<MediaCommand.Kind>) -> NowPlaying {
        NowPlaying(id: "1", title: "Song", appID: "music", appName: "Music", isPlaying: isPlaying, commands: commands)
    }

    @Test func pausingIsAskedForInTheWayTheAppAccepts() {
        #expect(song([.toggle, .pause]).toggling == .toggle)
        #expect(song([.play, .pause]).toggling == .pause)
        #expect(song(isPlaying: false, [.play, .pause]).toggling == .play)
        #expect(song(isPlaying: false, [.pause]).toggling == nil)
        #expect(song([.next]).toggling == nil)
    }

    private struct Media: MediaService {
        let said = ChangeBroadcaster<NowPlaying?>()
        let first: NowPlaying?

        func nowPlaying() -> AsyncStream<NowPlaying?> { said.stream(startingWith: first) }
        func state() -> AsyncStream<MediaSourceState> { AsyncStream { $0.finish() } }
        func send(_ command: MediaCommand) async {}
        func players() async -> [MediaPlayerApp] { [] }
        @MainActor func openApp(_ id: String) {}
    }

    @Test func theInstantBetweenTwoTracksIsNotAnEnd() async {
        var other = song([.toggle])
        other.id = "2"
        let media = Media(first: song([.toggle]))
        var words = media.steadyNowPlaying(patience: .milliseconds(30)).makeAsyncIterator()
        #expect(await words.next()??.id == "1")
        media.said.send(nil)
        media.said.send(other)
        #expect(await words.next()??.id == "2")
        // This one lasts.
        media.said.send(nil)
        #expect(await words.next() == .some(nil))
        media.said.send(other)
        #expect(await words.next()??.id == "2")
    }

    @Test func thatNothingPlaysIsSaidAtOnceInTheBeginning() async {
        let media = Media(first: nil), start = ContinuousClock.now
        var words = media.steadyNowPlaying(patience: .seconds(600)).makeAsyncIterator()
        #expect(await words.next() == .some(nil))
        #expect(ContinuousClock.now - start < .seconds(300))
    }

    /// However long the title is.
    @Test(arguments: [CGSize(width: 185, height: 32), CGSize(width: 230, height: 38), .zero])
    func theNoticeOfATrackIsOneLineBelowTheCamera(notch: CGSize) {
        let peek = Peek(symbol: "music.note", isTrack: true, title: String(repeating: "a", count: 200), message: String(repeating: "b", count: 200))
        let size = NotchLayout.size(for: .peek(peek), notch: notch)
        #expect(size.height == notch.height + 6 + NotchLayout.noticeCover + NotchLayout.noticeCoverInset)
        #expect(size.width > notch.width)
        #expect(size.height < NotchLayout.size(for: .peek(Peek(symbol: "bell", title: peek.title, message: peek.message)), notch: notch).height)
    }
}
