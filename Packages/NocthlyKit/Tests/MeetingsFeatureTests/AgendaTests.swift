import Foundation
@testable import MeetingsFeature
import NocthlyCore
import NocthlyDemo
import Testing

@Suite @MainActor struct AgendaTests {
    private let clock = MeetingSamples.clock
    private var calendar: Calendar { clock.calendar }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
    }

    private func item(_ id: String, _ start: Date, _ end: Date, isAllDay: Bool = false) -> AgendaItem {
        AgendaItem(CalendarEvent(id: id, title: id, start: start, end: end, isAllDay: isAllDay), meeting: nil)
    }

    @Test func eachViewHasItsDays() throws {
        let day = try date(2026, 1, 31, 15)
        #expect(AgendaSpan(.upcoming, around: day, calendar: calendar) == nil)
        let one = try #require(AgendaSpan(.day, around: day, calendar: calendar))
        #expect(try one.days == [date(2026, 1, 31)] && one.end == date(2026, 2, 1))
        let week = try #require(AgendaSpan(.week, around: day, calendar: calendar))
        #expect(try week.days.count == 7 && week.start == date(2026, 1, 25))
        let month = try #require(AgendaSpan(.month, around: day, calendar: calendar))
        #expect(try month.days.count == 42 && month.start == date(2025, 12, 28))
        #expect(!month.isMain(month.start, calendar: calendar) && month.isMain(day, calendar: calendar))
        // February has no 31st, and is not skipped.
        #expect(calendar.component(.month, from: month.moved(by: 1, calendar: calendar)) == 2)
        #expect(try week.moved(by: -1, calendar: calendar) == date(2026, 1, 24))
    }

    @Test func eventsAtTheSameTimeShareTheWidth() throws {
        let day = try date(2026, 1, 20)
        let column = DayColumn([
            item("a", try date(2026, 1, 20, 9), try date(2026, 1, 20, 11)), item("b", try date(2026, 1, 20, 10), try date(2026, 1, 20, 10, 30)),
            item("c", try date(2026, 1, 20, 10, 30), try date(2026, 1, 20, 12)), item("d", try date(2026, 1, 20, 14), try date(2026, 1, 20, 14, 5)),
            item("night", try date(2026, 1, 20, 23), try date(2026, 1, 21, 2)), item("other", try date(2026, 1, 21, 9), try date(2026, 1, 21, 10)),
        ], day: day, calendar: calendar)
        let slots = Dictionary(uniqueKeysWithValues: column.slots.map { ($0.id, $0) })
        #expect(slots["a"]?.columns == 2 && slots["a"]?.column == 0)
        // It takes the place of the one that ended.
        #expect(slots["b"]?.column == 1 && slots["c"]?.column == 1)
        #expect(slots["d"]?.columns == 1 && abs((slots["d"].map { $0.bottom - $0.top } ?? 0) - DayColumn.shortest) < 0.001)
        #expect(slots["night"]?.bottom == 24 && slots["other"] == nil)
        let next = DayColumn([item("night", try date(2026, 1, 20, 23), try date(2026, 1, 21, 2))], day: try date(2026, 1, 21), calendar: calendar)
        #expect(next.slots.first?.top == 0 && next.slots.first?.bottom == 2)
    }

    @Test func wholeDaysAreBarsThatDoNotCover() throws {
        let week = try #require(AgendaSpan(.week, around: try date(2026, 1, 20), calendar: calendar))
        let lane = LongLane([
            item("a", try date(2026, 1, 10), try date(2026, 1, 20), isAllDay: true), item("b", try date(2026, 1, 19), try date(2026, 1, 21), isAllDay: true),
            item("c", try date(2026, 1, 20), try date(2026, 1, 21), isAllDay: true),
            item("x0", try date(2026, 1, 20), try date(2026, 1, 21), isAllDay: true), item("x1", try date(2026, 1, 20), try date(2026, 1, 21), isAllDay: true),
            item("x2", try date(2026, 1, 20), try date(2026, 1, 21), isAllDay: true),
        ], span: week)
        let bars = Dictionary(uniqueKeysWithValues: lane.bars.map { ($0.id, $0) })
        // From Sunday the 18th: it ends as the 20th begins.
        #expect(bars["a"]?.first == 0 && bars["a"]?.count == 2)
        #expect(bars["b"]?.first == 1 && bars["b"]?.count == 2 && bars["b"]?.lane == 1)
        #expect(bars["c"]?.lane == 0 && lane.lanes == 3 && lane.hidden == [2: 2])
    }

    @Test func anAssistedMeetingTakesThePlaceOfItsEvent() throws {
        let start = try date(2026, 1, 20, 9), end = try date(2026, 1, 20, 10)
        let event = CalendarEvent(id: "e", title: "Weekly", start: start, end: end)
        var linked = Meeting(title: "Weekly", appName: "Zoom", startedAt: start, endedAt: end)
        linked.event = LinkedEvent(event)
        let loose = Meeting(title: "Solta", appName: "Zoom", startedAt: end, endedAt: end.addingTimeInterval(600))
        let items = AgendaItem.all([event], meetings: [loose, linked])
        #expect(items.map(\.title) == ["Weekly", "Solta"] && items.map { $0.meeting?.id } == [linked.id, loose.id])
        // Its event is gone from the calendar, and the meeting was still there.
        #expect(AgendaItem.all([], meetings: [linked]).count == 1)
    }

    // MARK: Going around

    private func model(_ view: AgendaView = .week) -> (AgendaModel, SettingsStore) {
        var services = AppServices.demo()
        services.calendar = DemoCalendar(MeetingSamples.month)
        let settings = SettingsStore(fileURL: nil)
        settings.settings.meetings.agenda = view
        return (AgendaModel(services: services, settings: settings, clock: clock), settings)
    }

    @Test func goesAroundAndComesBackToToday() async {
        let (agenda, settings) = model()
        #expect(agenda.view == .week && agenda.isAtToday)
        agenda.move(by: 1)
        #expect(!agenda.isAtToday && agenda.depth == 1 && agenda.isLoading)
        agenda.goToToday()
        #expect(agenda.isAtToday && agenda.depth == 0)
        agenda.show(.month)
        #expect(settings.settings.meetings.agenda == .month)
        agenda.move(by: 2)
        let day = agenda.span?.days[10] ?? .distantPast
        agenda.open(day)
        #expect(agenda.view == .day && agenda.day == day)
    }

    @Test func aDayOfAWeekThatWasReadIsThereAtOnce() async throws {
        let (agenda, _) = model()
        await agenda.load(in: nil)
        #expect(!agenda.isLoading && !agenda.items(with: []).isEmpty)
        let item = try #require(agenda.items(with: []).first)
        agenda.select(item)
        #expect(agenda.selected == item.id)
        agenda.open(clock.now())
        #expect(!agenda.isLoading && !agenda.events.isEmpty && agenda.selected == nil)
        agenda.forget()
        #expect(agenda.events.isEmpty && agenda.isLoading)
    }
}
