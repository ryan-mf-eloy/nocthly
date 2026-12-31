import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMeetings

private let start = Date(timeIntervalSince1970: 1_800_000_000)

private func event(_ title: String, id: String? = nil, link: String? = nil, minutes: Double = -2) -> CalendarEvent {
    CalendarEvent(
        id: id ?? title, title: title, start: start.addingTimeInterval(minutes * 60), end: start.addingTimeInterval((minutes + 30) * 60),
        joinURL: link.flatMap(URL.init(string:))
    )
}

/// What makes two calls the same one.
struct CallHistoryTests {
    private let zoom = DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom")
    private let teams = DetectedMeeting(bundleID: "com.microsoft.teams2", appName: "Teams")

    private func named(_ title: String) -> DetectedMeeting { DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom", title: title) }

    /// Whether the second call, some time after the first one ended, is the same.
    private func returns(
        _ first: DetectedMeeting, _ firstEvent: CalendarEvent? = nil, then second: DetectedMeeting, _ secondEvent: CalendarEvent? = nil,
        after silence: TimeInterval = 60
    ) -> Bool {
        var history = CallHistory()
        _ = history.arrive(first, event: firstEvent, at: start)
        let end = start.addingTimeInterval(1800)
        history.leave(at: end)
        return history.arrive(second, event: secondEvent, at: end.addingTimeInterval(silence))
    }

    @Test func aCallThatDropsAndComesBackIsTheSame() {
        #expect(returns(zoom, then: zoom))
        #expect(returns(named("Revisão"), then: named("revisao ")))
        #expect(returns(named("Revisão"), event("Revisão"), then: named("Revisão"), event("Revisão")))
    }

    /// The names of the windows, and the calendar, may be missing one of the times.
    @Test func whatIsMissingDoesNotMakeItAnother() {
        #expect(returns(named("Revisão"), then: zoom) && returns(zoom, then: named("Revisão")))
        #expect(returns(zoom, event("Revisão"), then: zoom))
    }

    @Test func anotherAppTitleOrEventIsAnotherMeeting() {
        #expect(!returns(zoom, then: teams))
        #expect(!returns(named("Revisão"), then: named("Planejamento")))
        #expect(!returns(zoom, event("Revisão"), then: zoom, event("Planejamento")))
        // The first one was in no calendar, and this one is.
        #expect(!returns(zoom, then: zoom, event("Planejamento")))
    }

    /// The person left the page of the browser for the app.
    @Test func theSameEventIsTheSameMeetingInAnotherApp() {
        let chrome = DetectedMeeting(bundleID: "com.google.Chrome", appName: "Chrome")
        #expect(returns(chrome, event("Revisão"), then: zoom, event("Revisão")))
    }

    @Test func anHourOfSilenceEndsIt() {
        #expect(returns(zoom, then: zoom, after: CallHistory.memory))
        #expect(!returns(zoom, then: zoom, after: CallHistory.memory + 1))
    }

    /// The hour counts from the end of the call, however long it was.
    @Test func aLongCallIsRememberedToo() {
        var history = CallHistory()
        _ = history.arrive(zoom, event: nil, at: start)
        history.leave(at: start.addingTimeInterval(3 * 3600))
        let wasHere = history.arrive(zoom, event: nil, at: start.addingTimeInterval(3 * 3600 + 300))
        #expect(wasHere)
    }

    /// Two meetings, one after the other, and back to the first one.
    @Test func eachMeetingIsRemembered() {
        var history = CallHistory()
        let known = ["Revisão", "Planejamento", "Revisão"].enumerated().map { index, title in
            history.arrive(named(title), event: nil, at: start.addingTimeInterval(Double(index) * 60))
        }
        #expect(known == [false, false, true])
    }
}

/// What the controller finds out about a call that was noticed.
struct CallDetailsTests {
    private static let chrome = DetectedMeeting(bundleID: "com.google.Chrome", appName: "Chrome")

    /// Listens as the notices do, so that the detector runs.
    private func listen(to studio: Studio) async -> Task<Void, Never> {
        let stream = studio.control.detected()
        let listening = Task { for await _ in stream {} }
        await eventually("the detector") { studio.detector.listeners == 1 }
        return listening
    }

    private func arrive(_ call: DetectedMeeting, in studio: Studio) async -> CallDetails {
        studio.detector.detect(call)
        await eventually("the call") { await studio.control.activeCall == call }
        return await studio.control.details(of: call)
    }

    private func leave(_ studio: Studio) async {
        studio.detector.detect(nil)
        await eventually("the end of the call") { await studio.control.activeCall == nil }
    }

    @Test func aCallInABrowserTakesTheServiceOfItsEvent() async {
        for (link, name) in [
            ("https://meet.google.com/abc-defg-hij", "Google Meet"), ("https://acme.zoom.us/j/1", "Zoom"),
            ("https://teams.microsoft.com/l/meetup-join/1", "Microsoft Teams"),
        ] {
            let studio = Studio(calendar: FakeCalendar(items: [event("Revisão", link: link)]))
            let listening = await listen(to: studio)
            let details = await arrive(Self.chrome, in: studio)
            #expect(details.call.appName == name && details.call.bundleID == Self.chrome.bundleID)
            #expect(details.event?.title == "Revisão" && !details.isReturning)
            listening.cancel()
        }
    }

    /// An event at the same hour without a link of a call, or with one of somewhere else, says nothing.
    @Test func withoutALinkTheBrowserIsAllThatIsKnown() async {
        let studio = Studio(calendar: FakeCalendar(items: [event("Dentista", link: "https://clinic.example/booking"), event("Foco")]))
        let listening = await listen(to: studio)
        #expect(await arrive(Self.chrome, in: studio) == CallDetails(call: Self.chrome))
        listening.cancel()
    }

    /// What the detector read in the window is worth more than the calendar.
    @Test func aServiceAlreadyKnownStays() async {
        let studio = Studio(calendar: FakeCalendar(items: [event("Revisão", link: "https://acme.zoom.us/j/1")]))
        let listening = await listen(to: studio)
        let meet = DetectedMeeting(bundleID: "com.google.Chrome", appName: "Google Meet")
        #expect(await arrive(meet, in: studio) == CallDetails(call: meet))
        listening.cancel()
    }

    @Test func aCallThatComesBackSaysSo() async {
        let studio = Studio()
        let listening = await listen(to: studio)
        #expect(await !arrive(Studio.zoom, in: studio).isReturning)
        await leave(studio)
        await studio.clock.advance(by: 600)
        #expect(await arrive(Studio.zoom, in: studio).isReturning)
        await leave(studio)
        await studio.clock.advance(by: CallHistory.memory + 60)
        #expect(await !arrive(Studio.zoom, in: studio).isReturning)
        listening.cancel()
    }

    /// Nobody waits for a calendar that does not answer.
    @Test func aStuckCalendarTakesASecond() async {
        let studio = Studio(calendar: FakeCalendar(isStuck: true))
        let listening = await listen(to: studio)
        studio.detector.detect(Self.chrome)
        await eventually("the call") { await studio.control.activeCall == Self.chrome }
        async let details = studio.control.details(of: Self.chrome)
        await studio.clock.waitForSleeper(in: 1)
        await studio.clock.advance(by: 1)
        #expect(await details == CallDetails(call: Self.chrome))
        listening.cancel()
    }

    /// What it says later still names the call, and the call that comes back is the same.
    @Test func aSlowCalendarIsHeardLater() async {
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        let meet = event("Revisão", link: "https://meet.google.com/abc-defg-hij")
        let isOpen = MutexBox(false)
        let studio = Studio(calendar: FakeCalendar(items: [meet], wait: { if !isOpen.withLock({ $0 }) { for await _ in gate {} } }))
        let listening = await listen(to: studio)
        studio.detector.detect(Self.chrome)
        await eventually("the call") { await studio.control.activeCall == Self.chrome }
        async let first = studio.control.details(of: Self.chrome)
        await studio.clock.waitForSleeper(in: 1)
        await studio.clock.advance(by: 1)
        #expect(await first == CallDetails(call: Self.chrome))
        isOpen.withLock { $0 = true }
        open.finish()
        await eventually("its name") { await studio.control.details(of: Self.chrome).call.appName == "Google Meet" }
        await leave(studio)
        #expect(await arrive(Self.chrome, in: studio).isReturning)
        listening.cancel()
    }

    @Test func theMeetingIsNamedAfterTheServiceAndNotTheBrowser() async throws {
        let studio = Studio(calendar: FakeCalendar(items: [event("Revisão", link: "https://meet.google.com/abc-defg-hij")]))
        let listening = await listen(to: studio)
        _ = await arrive(Self.chrome, in: studio)
        let id = try await studio.begin(Self.chrome)
        await studio.eventuallyLive("the service") { $0.record.meeting.appName == "Google Meet" && $0.app == Self.chrome.bundleID }
        #expect(studio.meetings[id]?.meeting.appName == "Google Meet")
        await studio.control.stop()
        listening.cancel()
    }
}
