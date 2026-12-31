import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMeetings

struct EventMatcherTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let zoom = DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom")
    private static let page = DetectedMeeting(bundleID: "com.google.Chrome", appName: "Google Chrome")
    private static let meet = DetectedMeeting(bundleID: "com.google.Chrome", appName: "Google Meet")
    private static let zoomLink = "https://acme.zoom.us/j/1", meetLink = "https://meet.google.com/abc"

    /// - Parameters: `from` and `to` are minutes from now.
    private static func event(
        _ title: String, _ from: Double, _ to: Double, with people: [String] = [], at url: String? = nil, isAllDay: Bool = false,
        in room: String? = nil, reply: EventReply? = nil
    ) -> CalendarEvent {
        CalendarEvent(
            id: title, title: title, start: now.addingTimeInterval(from * 60), end: now.addingTimeInterval(to * 60),
            isAllDay: isAllDay, attendees: people, joinURL: url.flatMap(URL.init(string:)), location: room, reply: reply
        )
    }

    struct Case: CustomTestStringConvertible, Sendable {
        var testDescription: String
        var call: DetectedMeeting?
        var events: [CalendarEvent]
        /// The title of the event, or `nil` for a meeting out of the calendar.
        var expected: String?

        init(_ name: String, _ call: DetectedMeeting?, _ events: [CalendarEvent], _ expected: String?) {
            (testDescription, self.call, self.events, self.expected) = (name, call, events, expected)
        }
    }

    private static func named(_ title: String) -> DetectedMeeting { DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom", title: title) }

    static let cases: [Case] = [
        Case("the one going on, by its link", zoom, [event("A", -2, 28, with: ["Ana"], at: zoomLink), event("B", -2, 28, with: ["Theo"], at: meetLink)], "A"),
        Case("the same two, on the other service", meet, [event("A", -2, 28, with: ["Ana"], at: zoomLink), event("B", -2, 28, with: ["Theo"], at: meetLink)], "B"),
        Case("a name beats a link", named("Planejamento do trimestre"), [event("Revisão", -2, 28, at: zoomLink), event("Planejamento do trimestre", 5, 35)], "Planejamento do trimestre"),
        Case("a name is enough on another service", named("Planejamento do trimestre"), [event("Planejamento do trimestre", -2, 28, at: meetLink)], "Planejamento do trimestre"),
        Case("only people, no link", zoom, [event("A", -2, 28, with: ["Ana"])], "A"),
        Case("started by hand, before any call", nil, [event("A", -2, 28, with: ["Ana"], at: zoomLink)], "A"),
        Case("early", zoom, [event("A", 12, 42, with: ["Ana"], at: zoomLink)], "A"),
        Case("late, after it should have ended", zoom, [event("A", -45, -15, with: ["Ana"], at: zoomLink)], "A"),
        Case("just before the next one", zoom, [event("A", -56, 4, with: ["Ana"], at: zoomLink), event("B", 4, 34, with: ["Theo"], at: zoomLink)], "B"),
        Case("a short one inside a long one", zoom, [event("A", -60, 60, with: ["Ana"], at: zoomLink), event("B", -1, 29, with: ["Theo"], at: zoomLink)], "B"),
        Case("the accepted one of two", zoom, [event("A", -1, 29, with: ["Ana"], at: zoomLink, reply: .accepted), event("B", -1, 29, with: ["Theo"], at: zoomLink, reply: .pending)], "A"),
        Case("two that nobody can tell apart", zoom, [event("A", -1, 29, with: ["Ana"], at: zoomLink), event("B", -1, 29, with: ["Theo"], at: zoomLink)], nil),
        Case("a page that does not say whose it is", page, [event("A", -1, 29, at: meetLink)], "A"),
        Case("a call of nobody, during an event on another service", zoom, [event("A", -10, 50, with: ["Ana"], at: meetLink)], nil),
        Case("a call during a lunch", zoom, [event("Almoço", -10, 50, with: ["Ana"], in: "Rua Augusta")], nil),
        Case("declined", zoom, [event("A", -1, 29, with: ["Ana"], at: zoomLink, reply: .declined)], nil),
        Case("all day", zoom, [event("Férias da Priya", -600, 600, with: ["Priya"], isAllDay: true)], nil),
        Case("time of one's own", zoom, [event("Foco", -30, 60)], nil),
        Case("too far", zoom, [event("Ontem", -1500, -1470, with: ["A"]), event("Mais tarde", 120, 150, with: ["A"], at: zoomLink)], nil),
        Case("people alone, not yet", zoom, [event("A", 13, 43, with: ["Ana"])], nil),
        Case("an empty day", zoom, [], nil),
    ]

    @Test(arguments: cases) func findsTheEventOfACall(_ example: Case) {
        #expect(EventMatcher.event(for: example.call, in: example.events, at: Self.now)?.title == example.expected)
        #expect(EventMatcher.event(for: example.call, in: example.events.reversed(), at: Self.now)?.title == example.expected)
    }
}
