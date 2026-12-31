import Foundation
import NocthlyCore
import Testing
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import NocthlyMeetings

struct ScreenWatcherTests {
    private let id = UUID()
    private static let zoom = WindowSnapshot(id: 7, title: "Zoom Meeting", bundleID: "us.zoom.xos", frame: CGRect(x: 0, y: 0, width: 1200, height: 800))
    private static let budget = "Orçamento de marketing: campanha de abril em 42 mil, parcerias com 3 comunidades"
    private static let schedule = "Cronograma do trimestre: desenho em julho, teste fechado em agosto, lançamento dia 14"
    private let capture = FakeCapture(windows: [zoom])
    private let meetings: FakeMeetings
    private let watcher: ScreenWatcher
    private let subject = ScreenWatcher.Subject(bundleID: "us.zoom.xos")

    init() {
        meetings = FakeMeetings([MeetingRecord(meeting: Meeting(id: id, title: "Revisão", appName: "Zoom"))])
        watcher = ScreenWatcher(meetingID: id, capture: capture, meetings: meetings, tools: capture.tools)
    }

    @discardableResult
    private func look(at time: TimeInterval) async throws -> ScreenWatcher.Look { try await watcher.look(at: subject) { time } }
    private var shots: [MeetingShot] { meetings[id]?.shots ?? [] }

    @Test func keepsOneImagePerSlide() async throws {
        capture.show(.share(1), text: Self.schedule)
        let glimpse = try await look(at: 60)
        #expect(glimpse.shot == nil && glimpse.snapshots == .waiting)
        let look = try await look(at: 65)
        let first = try #require(look.shot)
        #expect(look.snapshots == .taking)
        // It was already there at the first look, and only the shared part is kept.
        #expect(first.time == 60)
        #expect(first.fileName.hasPrefix("01-00-"))
        #expect(first.recognizedText == Self.schedule)
        let kept = try #require(FakePicture(Data(contentsOf: meetings.folder(for: id).appending(path: first.fileName))))
        #expect(abs(kept.width - FakePicture.stage.width) <= 4 && abs(kept.height - FakePicture.stage.height) <= 4)

        for moment in 1..<5 {
            capture.show(.share(1, moment: moment), text: Self.schedule)
            let same = try await self.look(at: 65 + Double(moment) * 5)
            #expect(same.shot == nil && same.snapshots == .taking)
        }
        #expect(capture.state.withLock { $0.recognitions } == 2)

        capture.show(.share(2), text: Self.budget)
        try await self.look(at: 90)
        #expect(try await self.look(at: 95).shot?.time == 90)
        // Back to the first slide: it is already kept.
        capture.show(.share(1), text: Self.schedule)
        try await self.look(at: 100)
        #expect(try await self.look(at: 105).shot == nil)
        #expect(shots.count == 2)
    }

    @Test func aDeletedImageDoesNotComeBack() async throws {
        capture.show(.share(1), text: Self.schedule)
        try await look(at: 0)
        let shot = try #require(try await look(at: 5).shot)
        try await meetings.deleteShot(id: shot.id, from: id)
        for time in [10.0, 15, 40] {
            let look = try await look(at: time)
            #expect(look.shot == nil && look.snapshots == .taking)
        }
        #expect(shots.isEmpty)
    }

    @Test func facesAreNeverKept() async throws {
        for (time, picture) in [FakePicture.gallery(), .gallery(moment: 1), .speaker(), .speaker(moment: 1), .speaker(moment: 1), .speaker(moment: 1)].enumerated() {
            capture.show(picture, text: "Marina Alves")
            let look = try await look(at: Double(time) * 5)
            #expect(look.shot == nil && look.snapshots == .waiting)
        }
        #expect(capture.state.withLock { $0.targets.isEmpty && $0.recognitions == 0 })
    }

    @Test func theOwnShareIsNotKept() async throws {
        capture.show(.share(1), text: Self.schedule, around: "You are presenting to everyone")
        try await look(at: 0)
        for time in [5.0, 10] {
            let look = try await look(at: time)
            #expect(look.shot == nil && look.snapshots == .waiting)
        }
        #expect(shots.isEmpty && capture.state.withLock { $0.recognitions } == 2)

        // Outside the window there is only the bar that says so. Nothing is captured at all.
        capture.state.withLock { state in
            state.windows.insert(WindowSnapshot(
                id: 9, title: "zoom share toolbar window", bundleID: "us.zoom.xos", frame: CGRect(x: 300, y: 0, width: 400, height: 40), layer: 25
            ), at: 0)
            state.glances = 0
        }
        #expect(try await look(at: 15).snapshots == .waiting)
        #expect(capture.state.withLock { $0.glances } == 0)
    }

    /// Some apps have one window for calls and for messages, and these can talk about sharing and leaving.
    @Test func aConversationIsNotASharedScreen() async throws {
        let discord = ScreenWatcher.Subject(bundleID: "com.hnc.Discord", title: "#geral")
        let messages = "Ana is sharing the numbers of the quarter. I have to leave now, turn on your video tomorrow and send the plan"
        capture.state.withLock { state in
            state.windows = [WindowSnapshot(
                id: 3, title: "#geral | Equipe - Discord", bundleID: "com.hnc.Discord", frame: CGRect(x: 0, y: 0, width: 1200, height: 800)
            )]
        }
        capture.show(.share(1), text: messages, around: "geral  anúncios  suporte")
        for time in [0.0, 5, 25, 45] { #expect(try await watcher.look(at: discord) { time }.snapshots == .waiting) }
        #expect(shots.isEmpty)

        capture.show(.share(2), text: Self.schedule, around: "Mute  Video  Leave")
        _ = try await watcher.look(at: discord) { 65 }
        #expect(try await watcher.look(at: discord) { 70 }.shot != nil)
    }

    @Test func aHiddenWindowPauses() async throws {
        capture.state.withLock { $0.windows = [] }
        #expect(try await look(at: 0).snapshots == .waiting)
        capture.show(.share(1), text: Self.schedule)
        capture.state.withLock { $0.windows = [Self.zoom] }
        try await look(at: 5)
        try await look(at: 10)
        capture.state.withLock { $0.windows[0].isOnScreen = false }
        #expect(try await look(at: 15).snapshots == .paused)
        capture.state.withLock { $0.windows = [] }
        #expect(try await look(at: 20).snapshots == .paused)
        capture.state.withLock { $0.windows = [Self.zoom] }
        try await look(at: 25)
        let back = try await look(at: 30)
        #expect(back.snapshots == .taking && back.shot == nil)
    }

    @Test func aCoveredWindowPausesOnceItStopsDrawing() async throws {
        let cover = WindowSnapshot(id: 1, title: "Notas", bundleID: "app", frame: CGRect(x: 0, y: 0, width: 1400, height: 900))
        capture.state.withLock { $0.windows = [cover, Self.zoom] }
        for moment in 0..<5 {
            capture.show(.share(1, moment: moment), text: Self.schedule)
            #expect(try await look(at: Double(moment) * 5).snapshots != .paused)
        }
        #expect(shots.count == 1)
        for time in [25.0, 30, 35] { try await look(at: time) }
        #expect(try await look(at: 40).snapshots == .paused)
        capture.show(.share(1, moment: 9), text: Self.schedule)
        #expect(try await look(at: 45).snapshots == .taking)
    }

    @Test func aVideoInsideTheSharedScreenGoesOnWithoutImages() async throws {
        capture.show(.share(1), text: Self.schedule)
        try await look(at: 0)
        try await look(at: 5)
        for moment in 0..<4 {
            var picture = FakePicture.share(1)
            picture.film(3, moment: moment, in: FakePicture.stage)
            capture.show(picture, text: "")
            let look = try await look(at: 10 + Double(moment) * 5)
            #expect(look.shot == nil && look.snapshots == .taking)
        }
        capture.show(.gallery(), text: "")
        #expect(try await look(at: 40).snapshots == .waiting)
        #expect(shots.count == 1)
    }

    @Test func aSlideThatArrivesBlurredIsReadAgain() async throws {
        capture.show(.share(1), text: "")
        for time in stride(from: 0.0, through: 15, by: 5) { #expect(try await look(at: time).snapshots == .waiting) }
        capture.show(.share(1), text: Self.schedule)
        let look = try await look(at: 20)
        #expect(look.shot?.time == 0 && look.snapshots == .taking)
        #expect(try await self.look(at: 25).shot == nil)

        // One that never says anything is not read forever.
        capture.show(.share(2), text: "")
        for index in 0..<30 { try await self.look(at: 30 + Double(index) * 5) }
        #expect(capture.state.withLock { $0.recognitions } == 4 + 6)
        #expect(shots.count == 1)
    }

    @Test func aFaceOverTheSlideIsNotANewSlide() async throws {
        func scene(_ moment: Int) -> FakePicture {
            var picture = FakePicture.share(1)
            picture.film(1, moment: moment, in: PixelArea(x: 262, y: 162, width: 40, height: 32))
            return picture
        }
        for moment in 0..<8 {
            capture.show(scene(moment), text: Self.schedule + " 10:4\(moment) AM")
            try await look(at: Double(moment) * 5)
        }
        #expect(shots.count == 1)
    }

    @Test func whatChangedMeanwhileWaits() async throws {
        capture.show(.share(1), text: Self.schedule)
        try await look(at: 0)
        // The full image shows something that the look before it did not.
        let tools = capture.tools
        var late = tools
        late.thumbnail = { _, _, _ in FakePicture.share(2).image }
        let watcher = ScreenWatcher(meetingID: id, capture: capture, meetings: meetings, tools: late)
        for time in [0.0, 5] { #expect(try await watcher.look(at: subject) { time }.shot == nil) }
        #expect(shots.isEmpty)
    }

    @Test func anImageOnDemandIsAlwaysSavedAndNotRepeated() async throws {
        capture.show(.share(1), text: Self.schedule)
        try await look(at: 60)
        let shot = try await watcher.captureNow(subject) { 62 }
        #expect(shot.time == 62)
        #expect(try Data(contentsOf: meetings.folder(for: id).appending(path: shot.fileName)) == FakePicture.share(1).data)
        let look = try await look(at: 65)
        #expect(look.shot == nil && look.snapshots == .taking)
        capture.show(.gallery(), text: "")
        _ = try await watcher.captureNow(subject) { 70 }
        #expect(shots.count == 2)
    }

    @Test func failuresLeaveNoFilesBehind() async throws {
        capture.show(.share(1), text: Self.schedule)
        try await look(at: 0)
        meetings.isFailing = true
        await #expect(throws: FakeFailure.self) { try await look(at: 5) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: meetings.folder(for: id).path).isEmpty)
        meetings.isFailing = false
        #expect(try await look(at: 30).shot != nil)

        capture.state.withLock { $0.fails = true }
        await #expect(throws: FakeFailure.self) { try await look(at: 35) }
        capture.state.withLock { $0.windows = [] }
        await #expect(throws: MeetingError.windowNotFound) { try await watcher.captureNow(subject) { 0 } }
    }

    @Test func nothingIsKeptAfterACancellation() async throws {
        capture.show(.share(1), text: Self.schedule)
        try await look(at: 0)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await look(at: 5)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(shots.isEmpty)
    }
}
