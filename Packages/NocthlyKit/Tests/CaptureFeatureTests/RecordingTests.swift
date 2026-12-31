import CoreGraphics
import Foundation
import NocthlyCapture
import NocthlyCore
import NocthlyDemo
@testable import NocthlyDesign
import Testing
@testable import CaptureFeature

@Suite struct TrimSelectionTests {
    @Test func theEndsNeverCross() {
        var trim = TrimSelection(duration: 10)
        trim.moveStart(to: 20)
        #expect(trim.start == 9.5)
        trim.reset()
        trim.moveEnd(to: -3)
        #expect(trim.end == 0.5)
        #expect(trim.length == 0.5)
        trim.moveStart(to: -1)
        #expect(trim.start == 0)
    }

    @Test func aTinyChangeIsNotACut() {
        var trim = TrimSelection(duration: 10)
        #expect(!trim.isTrimmed)
        trim.moveEnd(to: 9.97)
        #expect(!trim.isTrimmed)
        trim.moveEnd(to: 9)
        #expect(trim.isTrimmed)
        #expect(trim.range == 0...9)
    }

    @Test func shortAndEmptyVideos() {
        var short = TrimSelection(duration: 0.3)
        short.moveStart(to: 0.2)
        #expect(short.start == 0)
        #expect(!short.canTrim)
        let empty = TrimSelection(duration: 0)
        #expect(empty.x(of: 0, width: 100) == 0)
        #expect(empty.time(at: 50, width: 100) == 0)
    }

    @Test func placesOnTheStrip() {
        let trim = TrimSelection(duration: 40)
        #expect(trim.x(of: 10, width: 200) == 50)
        #expect(trim.time(at: 50, width: 200) == 10)
        #expect(trim.time(at: -10, width: 200) == 0)
        #expect(trim.time(at: 900, width: 200) == 40)
    }
}

@MainActor
@Suite struct RecordingDetailModelTests {
    @MainActor
    private struct Bench {
        let folder = TemporaryFolder()
        let captures = DemoCaptures()
        let notch = NotchModel()
        let item: CaptureItem
        let model: RecordingDetailModel
        var peek: Peek? { notch.state.peeks.last }

        init(trim: (@Sendable (CaptureItem, ClosedRange<TimeInterval>, Bool) async throws -> CaptureItem)? = nil, poster: CaptureError? = nil) throws {
            item = try folder.recording(duration: 10)
            captures.save(item)
            var services = AppServices.demo()
            services.captures = captures
            services.system = FakeSystem()
            var media = RecordingMedia(
                poster: { _ in if let poster { throw poster } else { TestImage.make() } },
                filmstrip: { _, count in Array(repeating: TestImage.make(), count: count) }, makesPlayer: false
            )
            if let trim {
                media.trim = { item, range, replaces, progress in
                    progress(0.5)
                    return try await trim(item, range, replaces)
                }
            }
            model = RecordingDetailModel(item: item, services: services, notch: notch, media: media)
        }
    }

    @Test func itLoadsThePosterAndTheStrip() async throws {
        let bench = try Bench()
        #expect(bench.model.phase == .loading)
        await bench.model.load()
        #expect(bench.model.phase == .ready)
        #expect(bench.model.poster != nil)
        #expect(bench.model.frames.count == RecordingDetailModel.frameCount)
        #expect(!bench.model.canSaveCut, "there is nothing to cut yet")
    }

    @Test func aBrokenVideoIsExplained() async throws {
        let bench = try Bench(poster: .unreadableVideo)
        await bench.model.load()
        #expect(bench.model.phase == .failed(CaptureText.message(for: CaptureError.unreadableVideo)))
    }

    @Test func theCutIsANewCapture() async throws {
        let bench = try Bench { item, range, replaces in
            #expect(range == 2...8)
            #expect(!replaces)
            var cut = item
            cut.id = UUID()
            cut.duration = range.upperBound - range.lowerBound
            return cut
        }
        await bench.model.load()
        bench.model.moveStart(to: 2)
        bench.model.moveEnd(to: 8)
        #expect(bench.model.position == 8)
        let ends = MutexBox((done: 0, closed: 0))
        bench.model.onDone = { ends.withLock { $0.done += 1 } }
        bench.model.onClose = { ends.withLock { $0.closed += 1 } }
        bench.model.finish()
        #expect(bench.model.progress != nil)
        #expect(!bench.model.canSaveCut, "one at a time")
        bench.model.finish()
        #expect(await eventually { bench.captures.captures(limit: 9).count == 2 && bench.model.progress == nil })
        #expect(bench.model.item == bench.item)
        #expect(ends.withLock { $0 } == (1, 0))
    }

    @Test func doneWithoutACutOnlyLeaves() async throws {
        let bench = try Bench { _, _, _ in throw CaptureError.saveFailed("x") }
        await bench.model.load()
        let closes = MutexBox(0)
        bench.model.onClose = { closes.withLock { $0 += 1 } }
        bench.model.finish()
        #expect(closes.withLock { $0 } == 1)
        #expect(bench.model.progress == nil)
    }

    @Test func replacingUpdatesTheSameCapture() async throws {
        let bench = try Bench { item, range, _ in
            var cut = item
            cut.duration = range.upperBound - range.lowerBound
            return cut
        }
        await bench.model.load()
        bench.model.moveStart(to: 4)
        bench.model.saveCut(replacing: true)
        #expect(await eventually { bench.model.item.duration == 6 && bench.model.phase == .ready })
        #expect(bench.captures.captures(limit: 9).map(\.duration) == [6])
        #expect(!bench.model.trim.isTrimmed)
        #expect(bench.model.trim.duration == 6)
    }

    @Test func aFailedCutChangesNothing() async throws {
        let bench = try Bench { _, _, _ in throw CaptureError.saveFailed("x") }
        await bench.model.load()
        bench.model.moveStart(to: 4)
        bench.model.saveCut(replacing: true)
        #expect(await eventually { bench.model.toast != nil })
        #expect(bench.model.progress == nil)
        #expect(bench.model.item == bench.item)
        #expect(bench.model.trim.start == 4)
    }

    @Test func aCancelledCutIsSilent() async throws {
        let bench = try Bench { item, _, _ in
            try await Task.sleep(for: .seconds(30))
            return item
        }
        await bench.model.load()
        bench.model.moveStart(to: 4)
        bench.model.saveCut(replacing: false)
        try await Task.sleep(for: .milliseconds(20))
        bench.model.cancelCut()
        try await Task.sleep(for: .milliseconds(20))
        #expect(bench.model.progress == nil)
        #expect(bench.model.toast == nil)
        #expect(bench.captures.captures(limit: 9).count == 1)
    }

    /// Any click outside closes the panel.
    @Test(arguments: [false, true])
    func aCutGoesOnAfterThePanelCloses(replacing: Bool) async throws {
        let bench = try Bench { item, range, replaces in
            try await Task.sleep(for: .milliseconds(60))
            var cut = item
            if !replaces { cut.id = UUID() }
            cut.duration = range.upperBound - range.lowerBound
            return cut
        }
        await bench.model.load()
        bench.model.moveStart(to: 4)
        bench.model.saveCut(replacing: replacing)
        bench.model.close()
        #expect(await eventually { bench.captures.captures(limit: 9).contains { $0.duration == 6 } })
        #expect(bench.captures.captures(limit: 9).count == (replacing ? 1 : 2))
        #expect(await eventually { bench.peek?.title == CapturePeeks.cut(bench.item).title })
        #expect(bench.peek?.route == bench.captures.captures(limit: 9).first { $0.duration == 6 }.map { .captures(capture: $0.id) })
    }

    @Test func aCutThatFailsAfterThePanelClosesIsNotSilent() async throws {
        let bench = try Bench { _, _, _ in
            try await Task.sleep(for: .milliseconds(30))
            throw CaptureError.saveFailed("x")
        }
        await bench.model.load()
        bench.model.moveStart(to: 4)
        bench.model.saveCut(replacing: true)
        bench.model.close()
        #expect(await eventually { bench.peek?.title == CapturePeeks.notCut(CaptureError.saveFailed("x")).title })
    }
}
