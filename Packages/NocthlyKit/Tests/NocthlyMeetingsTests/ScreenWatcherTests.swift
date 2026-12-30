import Foundation
import NocthlyCore
import Testing
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import NocthlyMeetings

private func window(_ id: UInt32, _ title: String, _ bundleID: String, width: Double = 1200, height: Double = 800) -> CapturableWindow {
    CapturableWindow(id: id, title: title, appName: "", bundleID: bundleID, frame: CGRect(x: 0, y: 0, width: width, height: height))
}

struct PerceptualHashTests {
    private func hash(_ image: Data) throws -> PerceptualHash { try #require(PerceptualHash(pixels: [UInt8](image))) }

    @Test func noiseBarelyMovesIt() throws {
        let slide = try hash(FakeScreen.slide(1))
        #expect(slide.distance(to: slide) == 0)
        let noisy = Data(FakeScreen.slide(1).enumerated().map { $0.offset % 5 == 0 ? $0.element &+ 1 : $0.element })
        #expect(try hash(noisy).distance(to: slide) < 0.04)
        #expect(try hash(FakeScreen.slide(2)).distance(to: slide) > 0.12)
    }

    @Test func flatPicturesDoNotFlicker() throws {
        let flat = try hash(FakeScreen.image { _, _ in 128 })
        let speckled = try hash(FakeScreen.image { column, row in UInt8(127 + (column * row) % 3) })
        #expect(flat.distance(to: speckled) == 0)
        #expect(PerceptualHash(pixels: [1, 2, 3]) == nil)
    }
}

struct MeetingWindowPickerTests {
    private func target(_ windows: [CapturableWindow], _ bundleID: String?, title: String? = nil, isAutomatic: Bool = true) -> CaptureTarget? {
        MeetingWindowPicker.target(in: windows, bundleID: bundleID, title: title, isAutomatic: isAutomatic) { $0 == nil ? 1 : 2 }
    }

    @Test func prefersTheMeetingOverTheHomeWindow() {
        let windows = [window(1, "Zoom Workplace", "us.zoom.xos", width: 1600), window(2, "Zoom Meeting", "us.zoom.xos"), window(3, "Notas", "app")]
        #expect(target(windows, "us.zoom.xos") == .window(id: 2))
    }

    @Test func aBrowserIsOnlyCapturedWhileItShowsTheMeeting() {
        let bank = [window(1, "Meu banco", "com.google.Chrome")]
        #expect(target(bank, "com.google.Chrome", title: "Meet: Revisão de lançamento") == nil)
        // The person asked for it.
        #expect(target(bank, "com.google.Chrome", isAutomatic: false) == .window(id: 1))
        let meet = bank + [window(2, "Meet – Revisão de lançamento", "com.google.Chrome", width: 900)]
        #expect(target(meet, "com.google.Chrome", title: "Revisão de lançamento") == .window(id: 2))
    }

    @Test func sharingTheOwnScreenCapturesTheDisplay() {
        let windows = [window(1, "Zoom Meeting", "us.zoom.xos"), window(2, "zoom share toolbar window", "us.zoom.xos", width: 400, height: 40)]
        #expect(target(windows, "us.zoom.xos") == .display(id: 2))
        let chrome = [window(1, "meet.google.com está compartilhando sua tela.", "com.google.Chrome", width: 500, height: 40)]
        #expect(target(chrome, "com.google.Chrome") == .display(id: 2))
    }

    @Test func withoutAnAppItLooksForKnownOnes() {
        #expect(target([window(1, "Planilha", "com.apple.Numbers"), window(2, "Weekly", "com.microsoft.teams2")], nil) == .window(id: 2))
        #expect(target([window(1, "Planilha", "com.apple.Numbers")], nil) == nil)
        #expect(target([window(1, "Planilha", "com.apple.Numbers")], nil, isAutomatic: false) == .display(id: 1))
    }
}

struct ScreenWatcherTests {
    private let id = UUID()
    private let clock = ManualClock()
    private let capture = FakeCapture(windows: [window(7, "Zoom Meeting", "us.zoom.xos")])
    private let meetings: FakeMeetings
    private let watcher: ScreenWatcher

    init() {
        meetings = FakeMeetings([MeetingRecord(meeting: Meeting(id: id, title: "Revisão", appName: "Zoom"))])
        watcher = ScreenWatcher(meetingID: id, capture: capture, meetings: meetings, tools: FakeScreen.tools, clock: clock)
    }

    private func look(at time: TimeInterval = 65) async throws -> MeetingShot? {
        try await watcher.captureIfChanged(bundleID: "us.zoom.xos", title: nil) { time }
    }

    @Test func savesOnlyWhatChanged() async throws {
        capture.show(FakeScreen.slide(1), text: "Cronograma do trimestre")
        let first = try #require(try await look())
        #expect(first.fileName.hasPrefix("01-05-"))
        #expect(first.recognizedText == "Cronograma do trimestre")
        #expect(try Data(contentsOf: meetings.folder(for: id).appending(path: first.fileName)) == FakeScreen.slide(1))
        #expect(try await look() == nil)
        #expect(try await look() == nil)
        #expect(capture.state.withLock { $0.recognitions } == 1)

        capture.show(FakeScreen.slide(2), text: "Orçamento de marketing")
        #expect(try await look(at: 90)?.recognizedText == "Orçamento de marketing")
        #expect(meetings[id]?.shots.count == 2)
    }

    @Test func movingFacesAreNotANewSlide() async throws {
        // The camera takes a corner of the window; the slide stays.
        func scene(_ face: Int) -> Data {
            FakeScreen.image { column, row in
                let isCamera = column < 14 && row < 16
                let value: Int = isCamera ? (column * 37 + row * 59) * (face + 3) % 255 : (column * 7 + row * 13) * 36 % 200
                return UInt8(value)
            }
        }
        capture.show(scene(1), text: "Cronograma do trimestre 10:41 AM")
        _ = try await look()
        capture.show(scene(2), text: "Cronograma do trimestre 10:42 AM")
        #expect(try await look() == nil)
        #expect(meetings[id]?.shots.count == 1)
    }

    @Test func anImageOnDemandIsAlwaysSaved() async throws {
        capture.show(FakeScreen.slide(1), text: "")
        _ = try await look()
        let shot = try await watcher.captureNow(bundleID: "us.zoom.xos", title: nil) { 70 }
        #expect(shot.recognizedText.isEmpty)
        #expect(meetings[id]?.shots.count == 2)
    }

    @Test func failuresLeaveNoFilesBehind() async throws {
        capture.show(FakeScreen.slide(1), text: "Texto")
        meetings.isFailing = true
        await #expect(throws: FakeFailure.self) { try await look() }
        #expect(try FileManager.default.contentsOfDirectory(atPath: meetings.folder(for: id).path).isEmpty)
        meetings.isFailing = false
        #expect(try await look() != nil)

        capture.show(Data(), text: "")
        await #expect(throws: MeetingError.emptyScreenshot) { try await look() }
        capture.state.withLock { $0.windows = [] }
        #expect(try await look() == nil)
        await #expect(throws: MeetingError.windowNotFound) { try await watcher.captureNow(bundleID: "us.zoom.xos", title: nil) { 0 } }
    }
}

struct EventMatcherTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let zoom = DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom")

    private func event(_ title: String, _ start: Double, _ end: Double, attendees: [String] = [], url: String? = nil, isAllDay: Bool = false) -> CalendarEvent {
        CalendarEvent(
            id: title, title: title, start: now.addingTimeInterval(start * 60), end: now.addingTimeInterval(end * 60),
            isAllDay: isAllDay, attendees: attendees, joinURL: url.flatMap(URL.init(string:))
        )
    }

    @Test func choosesTheMeetingWithTheRightLink() {
        let events = [
            event("Férias da Priya", -600, 600, attendees: ["Priya"], isAllDay: true), event("Foco", -30, 60),
            event("Revisão", -2, 28, attendees: ["Marina"], url: "https://acme.zoom.us/j/1"),
            event("Papo", -2, 28, attendees: ["Theo"], url: "https://meet.google.com/abc"),
        ]
        #expect(EventMatcher.event(for: zoom, in: events, at: now)?.title == "Revisão")
        let meet = DetectedMeeting(bundleID: "com.google.Chrome", appName: "Google Meet")
        #expect(EventMatcher.event(for: meet, in: events, at: now)?.title == "Papo")
    }

    @Test func aTitleBeatsALink() {
        let events = [event("Revisão", -2, 28, url: "https://acme.zoom.us/j/1"), event("Planejamento do trimestre", 5, 35)]
        let call = DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom", title: "Planejamento do trimestre")
        #expect(EventMatcher.event(for: call, in: events, at: now)?.title == "Planejamento do trimestre")
    }

    @Test func nothingFitsNothingIsChosen() {
        let events = [event("Foco", -30, 60), event("Ontem", -1500, -1470, attendees: ["A"]), event("Mais tarde", 120, 150, attendees: ["A"])]
        #expect(EventMatcher.event(for: zoom, in: events, at: now) == nil)
    }
}
