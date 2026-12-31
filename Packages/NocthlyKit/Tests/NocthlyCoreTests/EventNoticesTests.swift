import Foundation
import Testing
@testable import NocthlyCore

/// 5 January 2027, 09:00 UTC. No test reads the clock of the machine.
private let nine = Date(timeIntervalSince1970: 1_799_139_600)

private func at(_ minutes: Double) -> Date { nine.addingTimeInterval(minutes * 60) }

private func event(
    _ id: String = "a", at minutes: Double, uid: String? = nil, isAllDay: Bool = false, reply: EventReply? = nil
) -> CalendarEvent {
    CalendarEvent(id: id, title: id, start: at(minutes), end: at(minutes + 30), isAllDay: isAllDay, uid: uid, reply: reply)
}

@Suite struct EventNoticesTests {
    @Test func itIsToldAtItsTimeAndOnlyOnce() {
        var notices = EventNotices()
        let events = [event(at: 60)]
        #expect(notices.take(from: events, leads: [10], now: at(49)).isEmpty)
        #expect(notices.next(in: events, leads: [10], now: at(49)) == at(50))
        #expect(notices.take(from: events, leads: [10], now: at(50)) == events)
        #expect(notices.take(from: events, leads: [10], now: at(50)).isEmpty)
        #expect(notices.next(in: events, leads: [10], now: at(50)) == nil)
    }

    @Test func eachLeadCounts() {
        var notices = EventNotices()
        let events = [event(at: 60)]
        #expect(notices.next(in: events, leads: [5, 30], now: at(0)) == at(30))
        #expect(notices.take(from: events, leads: [5, 30], now: at(30)) == events)
        #expect(notices.next(in: events, leads: [5, 30], now: at(30)) == at(55))
        #expect(notices.take(from: events, leads: [5, 30], now: at(55)) == events)
    }

    @Test func theNextWakeIsTheEarliestOfAll() {
        let events = [event("late", at: 300), event("soon", at: 90), event("sooner", at: 80)]
        #expect(EventNotices().next(in: events, leads: [5, 15], now: at(0)) == at(65))
    }

    @Test func leadsThatPassedInTheMacsSleepAreOneNoticeWithTheMinutesLeft() throws {
        var notices = EventNotices()
        let events = [event(at: 60)]
        let told = notices.take(from: events, leads: [10, 15, 30], now: at(53.5))
        #expect(told == events)
        #expect(EventNotices.minutes(until: try #require(told.first), now: at(53.5)) == 7)
        #expect(notices.take(from: events, leads: [10, 15, 30], now: at(54)).isEmpty)
    }

    @Test func whatHasBegunIsNoNews() {
        var notices = EventNotices()
        #expect(notices.take(from: [event(at: 60)], leads: [10], now: at(60)).isEmpty)
        #expect(notices.next(in: [event(at: 60)], leads: [10], now: at(75)) == nil)
    }

    @Test func wholeDaysAndDeclinedOnesDoNotCount() {
        var notices = EventNotices()
        let events = [event("day", at: 60, isAllDay: true), event("no", at: 60, reply: .declined), event("maybe", at: 60, reply: .pending)]
        #expect(notices.take(from: events, leads: [10], now: at(55)).map(\.id) == ["maybe"])
        #expect(notices.next(in: Array(events.prefix(2)), leads: [10], now: at(0)) == nil)
    }

    @Test func aMeetingThatMovesIsToldAboutAgain() {
        var notices = EventNotices()
        #expect(notices.take(from: [event(at: 60)], leads: [10], now: at(50)).count == 1)
        #expect(notices.next(in: [event(at: 120)], leads: [10], now: at(51)) == at(110))
        #expect(notices.take(from: [event(at: 120)], leads: [10], now: at(110)).count == 1)
    }

    @Test func theCopyInAnotherAccountIsTheSameMeeting() {
        var notices = EventNotices()
        #expect(notices.take(from: [event("mac", at: 60, uid: "u")], leads: [10], now: at(50)).count == 1)
        #expect(notices.take(from: [event("google", at: 60, uid: "u")], leads: [10], now: at(51)).isEmpty)
        // Another occurrence of the series has the same identifier.
        #expect(notices.take(from: [event("google", at: 80, uid: "u")], leads: [10], now: at(70)).count == 1)
    }

    @Test func withNoLeadsThereIsNothingToWaitFor() {
        var notices = EventNotices()
        #expect(notices.take(from: [event(at: 5)], leads: [], now: at(0)).isEmpty)
        #expect(notices.next(in: [event(at: 5)], leads: [], now: at(0)) == nil)
    }

    @Test func theMinutesAreNeverLessThanOne() {
        #expect(EventNotices.minutes(until: event(at: 10), now: at(0)) == 10)
        #expect(EventNotices.minutes(until: event(at: 10), now: at(0.01)) == 10)
        #expect(EventNotices.minutes(until: event(at: 10), now: at(9.9)) == 1)
    }

    @Test func tenMinutesUnlessThePersonSaysOtherwise() throws {
        #expect(AppSettings().meetings.minutesBefore == [10])
        var settings = AppSettings()
        settings.meetings.minutesBefore = []
        let kept = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(kept.meetings.minutesBefore.isEmpty)
    }

    /// It is the smallest of the notices, however long the title is.
    @Test(arguments: [CGSize(width: 185, height: 32), CGSize(width: 230, height: 38), .zero])
    func theNotchGrowsALittle(notch: CGSize) {
        func size(_ peek: Peek) -> CGSize { NotchLayout.size(for: .peek(peek), notch: notch) }
        let title = String(repeating: "a", count: 200)
        let coming = size(Peek(symbol: "calendar", event: .init(colorHex: "#7C7CFF"), title: title, message: "in 10 min"))
        #expect(coming.width > notch.width && coming.height > notch.height)
        #expect(coming.height < size(Peek(symbol: "music.note", isTrack: true, title: title)).height)
        #expect(coming.height < size(Peek(symbol: "bell", title: title)).height)
    }
}
