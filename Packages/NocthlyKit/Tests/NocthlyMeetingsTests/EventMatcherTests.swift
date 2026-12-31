import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMeetings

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
