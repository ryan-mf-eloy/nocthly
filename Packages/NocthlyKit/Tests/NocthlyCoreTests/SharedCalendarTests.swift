import Foundation
import Testing
@testable import NocthlyCore

/// What other people share is there to be seen.
@Suite struct SharedCalendarTests {
    private let start = Date(timeIntervalSince1970: 1_769_000_000)

    private func event(_ id: String, in calendar: String, title: String = "Busy", isShared: Bool? = true, reply: EventReply? = nil) -> CalendarEvent {
        CalendarEvent(
            id: id, title: title, start: start, end: start.addingTimeInterval(3600), attendees: ["Ana"], uid: "\(id)@google.com", accountID: "a",
            calendarID: calendar, reply: reply, isShared: isShared
        )
    }

    @Test func twoPeopleWhoAreBusyAtTheSameTimeAreTwo() {
        #expect(EventJoin.joined([event("1", in: "theo"), event("2", in: "marina")]).count == 2)
    }

    @Test func aMeetingWithOneOfThemIsOnceAndThePersons() throws {
        let joined = EventJoin.joined([event("1", in: "theo"), event("1", in: "me", isShared: nil, reply: .accepted)])
        let only = try #require(joined.first)
        #expect(joined.count == 1 && only.calendarID == "me" && only.isShared == nil && only.reply == .accepted)
    }

    @Test func nobodyIsRemindedOfTheMeetingsOfOthers() {
        var notices = EventNotices()
        let now = start.addingTimeInterval(-300)
        #expect(notices.take(from: [event("1", in: "theo")], leads: [10], now: now).isEmpty)
        #expect(notices.take(from: [event("2", in: "me", isShared: nil)], leads: [10], now: now).count == 1)
        #expect(!event("1", in: "theo").isWithOthers)
    }
}
