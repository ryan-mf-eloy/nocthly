import CoreGraphics
import Foundation
import NocthlyCore
@testable import NocthlyDesign
import Testing

@MainActor @Suite struct CoverStoreTests {
    private static func track(_ id: String, _ bytes: [UInt8]?) -> NowPlaying {
        NowPlaying(id: id, title: id, appID: "app", appName: "App", artwork: bytes.map { Data($0) })
    }

    private static func store(_ reads: MutexBox<Int>) -> CoverStore {
        CoverStore(decode: { data in
            reads.withLock { $0 += 1 }
            await Task.yield()
            guard let first = data.first, first > 0 else { return nil }
            return CoverArt(image: nil, small: nil, colors: CoverColors(pixels: [first, 0, 200, 255]))
        }, sleeve: { _ in CoverColors(tint: NTheme.Palette.accent) })
    }

    @Test func aCoverIsReadOnceForEverybody() async {
        let reads = MutexBox(0), store = Self.store(reads), track = Self.track("1", [10])
        #expect(store.ready(track) == nil)
        async let one = store.art(for: track)
        async let other = store.art(for: track)
        let colors = await [one.colors, other.colors]
        #expect(colors[0] == colors[1])
        #expect(store.ready(track)?.colors == colors[0])
        #expect(reads.withLock { $0 } == 1)
    }

    @Test func anotherPictureOfTheSameTrackIsReadToo() async {
        let reads = MutexBox(0), store = Self.store(reads)
        let first = await store.art(for: Self.track("1", [10])), second = await store.art(for: Self.track("1", [240]))
        #expect(first.colors != second.colors)
        #expect(reads.withLock { $0 } == 2)
    }

    /// Some apps leave it out when they only say that it was paused.
    @Test func aTrackKeepsItsCoverWhenItIsLeftOut() async {
        let store = Self.store(MutexBox(0))
        let first = await store.art(for: Self.track("1", [10]))
        #expect(await store.art(for: Self.track("1", nil)).colors == first.colors)
        #expect(await store.art(for: Self.track("2", nil)).colors == CoverColors(tint: NTheme.Palette.accent))
    }

    @Test func somethingThatIsNotAPictureGetsASleeve() async {
        let reads = MutexBox(0), store = Self.store(reads), broken = Self.track("1", [0])
        #expect(await store.art(for: broken).colors == CoverColors(tint: NTheme.Palette.accent))
        // And is not tried again and again.
        _ = await store.art(for: broken)
        #expect(reads.withLock { $0 } == 1)
    }

    @Test func onlyTheLastOnesAreKept() async {
        let store = Self.store(MutexBox(0))
        for index in 1...20 { _ = await store.art(for: Self.track("\(index)", [UInt8(index)])) }
        #expect(store.ready(Self.track("1", [1])) == nil)
        #expect(store.ready(Self.track("20", [20])) != nil)
        #expect(store.ready(Self.track("19", [19])) != nil)
    }

    @Test func theColoursAreReadFromTheWholePicture() throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(srgbRed: 0.9, green: 0.1, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        let pixels = CoverDecoder.pixels(of: try #require(context.makeImage()))
        #expect(pixels.count == CoverDecoder.sampleSide * CoverDecoder.sampleSide * 4)
        #expect(CoverColors(pixels: pixels).first.red > 0.3)
    }
}

@Suite struct PlayingRhythmTests {
    @Test func theMovementHasNoSeam() {
        for bar in PlayingRhythm.bars {
            #expect(bar.heights.first == bar.heights.last)
            #expect(bar.heights.allSatisfy { (PlayingRhythm.rest...1).contains($0) })
        }
    }

    /// Bars that go up and down together look like one.
    @Test func eachBarHasATimeOfItsOwn() {
        #expect(Set(PlayingRhythm.bars.map(\.duration)).count == PlayingRhythm.bars.count)
        // Nor do they start as a wall, which is what a picture of them would show.
        #expect(Set(PlayingRhythm.bars.map { $0.heights[0] }).count == PlayingRhythm.bars.count)
    }

    @Test func theBarsStayInsideTheirFrame() {
        let centers = PlayingRhythm.bars.indices.map(PlayingRhythm.center)
        #expect(centers.first == PlayingRhythm.width / 2)
        #expect(centers.last == PlayingRhythm.size.width - PlayingRhythm.width / 2)
        #expect(zip(centers, centers.dropFirst()).allSatisfy { $1 - $0 > PlayingRhythm.width })
    }
}

@MainActor @Suite struct PlayingBarsViewTests {
    private func movements(_ view: PlayingBarsView) -> Int {
        (view.layer?.sublayers ?? []).filter { $0.animation(forKey: "movement") != nil }.count
    }

    @Test func theyMoveOnlyWhileItPlays() {
        let view = PlayingBarsView(), color = NTheme.Palette.accent
        view.show(isPlaying: false, color: color)
        #expect(movements(view) == 0)
        view.show(isPlaying: true, color: color)
        #expect(movements(view) == PlayingRhythm.bars.count)
        view.show(isPlaying: false, color: color)
        #expect(movements(view) == 0)
        let heights = (view.layer?.sublayers ?? []).map(\.bounds.height)
        #expect(heights.allSatisfy { abs($0 - PlayingRhythm.width) < 0.01 })
    }

    @Test func aCoverOfAnotherColourDoesNotStartThemOver() {
        let view = PlayingBarsView()
        view.show(isPlaying: true, color: NTheme.Palette.accent)
        // One that was started again would come back.
        view.layer?.sublayers?.first?.removeAnimation(forKey: "movement")
        view.show(isPlaying: true, color: NTheme.Palette.warning)
        #expect(movements(view) == PlayingRhythm.bars.count - 1)
    }
}

@Suite struct MediaWordsTests {
    @Test func onlyWhatIsInTheWayIsAProblem() {
        #expect(MediaSourceState.everyApp.problem == nil)
        #expect(MediaSourceState.off.problem == nil)
        #expect(MediaSourceState.denied(app: "Spotify").problem?.contains("Spotify") == true)
        #expect(MediaSourceState.unavailable.problem != nil)
        #expect(MediaSourceState.automationSettings != nil)
    }
}
