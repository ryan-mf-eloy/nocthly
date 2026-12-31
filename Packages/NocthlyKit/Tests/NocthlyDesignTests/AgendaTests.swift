import Foundation
import NocthlyCore
import Testing
@testable import NocthlyDesign

struct AgendaTests {
    private let calendar: Calendar
    private let day: Date

    init() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo") ?? .gmt
        self.calendar = calendar
        day = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_020_520)) // Friday, 15 January 2027
    }

    private func at(_ hour: Double, day offset: Double = 0) -> Date { day.addingTimeInterval((hour + offset * 24) * 3600) }

    private func event(_ start: Double, _ end: Double, day: Double = 0, kind: NEvent.Kind = .event, isAllDay: Bool = false, people: [String] = []) -> NEvent {
        NEvent(id: "\(day)-\(start)", title: "\(start)", start: at(start, day: day), end: at(end, day: day), isAllDay: isAllDay, people: people, kind: kind)
    }

    private func layout(_ events: [NEvent], now: Double, width: CGFloat = 632) -> EventLineLayout {
        EventLineLayout(events, now: at(now), width: width, calendar: calendar)
    }

    // MARK: One day

    @Test func theNextOneHangsTheLongest() {
        let line = layout([event(10, 10.5), event(12.5, 13.5), event(15.5, 16.5, people: ["Ana"]), event(17, 17.75)], now: 14.6)
        #expect(line.notches.map(\.role) == [.past, .past, .next, .later])
        #expect(line.notches[2].height > line.notches[3].height && line.notches[3].height > line.notches[1].height)
        #expect(line.notches.map(\.x) == line.notches.map(\.x).sorted() && line.notches.allSatisfy { $0.x >= 0 && $0.maxX <= line.width })
        #expect(line.now.map { $0 > line.notches[1].maxX && $0 < line.notches[2].x } == true && line.elapsed == line.now)
    }

    @Test func whatIsGoingOnComesFirstUnlessSomethingIsAboutToStart() {
        #expect(layout([event(14, 15), event(16, 17)], now: 14.5).notches.map(\.role) == [.next, .later])
        // The call in five minutes says more than what ends then.
        #expect(layout([event(14, 15), event(15, 16)], now: 14.92).notches.map(\.role) == [.later, .next])
        // An afternoon of focus is not what one is waiting for.
        #expect(layout([event(13, 18), event(16, 17)], now: 14).notches.map(\.role) == [.later, .next])
    }

    @Test func overlapsHangLower() {
        let line = layout([event(15, 16), event(15.5, 16.25)], now: 14)
        #expect(line.notches.map(\.lane) == [0, 1] && line.notches[1].top == line.notches[0].bottom)
        let apart = layout([event(15, 16), event(16, 17)], now: 14)
        #expect(apart.notches.map(\.lane) == [0, 0] && apart.notches.map(\.top) == [0, 0])
        let three = layout([event(9, 10), event(9, 10), event(9, 10)], now: 20)
        #expect(Set(three.notches.map(\.lane)) == [0, 1, 2])
        for (first, second) in [(0, 1), (1, 2), (0, 2)] {
            let (a, b) = (three.notches[first], three.notches[second])
            #expect(a.bottom <= b.top || b.bottom <= a.top)
        }
    }

    @Test func shortOnesHangFromALongOne() {
        let line = layout([event(9, 17), event(11, 11.5), event(14, 15)], now: 9.5)
        #expect(line.notches[0].height < line.notches[1].height && line.notches.map(\.lane) == [0, 1, 1])
    }

    @Test func aFullDayScrollsInsteadOfShrinking() {
        let line = layout((8..<21).map { event(Double($0), Double($0) + 0.8) }, now: 12)
        #expect(line.width > 632 && line.scale >= EventLineLayout.tightest)
        #expect(layout([event(14, 15)], now: 12).width == 632)
    }

    @Test func aLongNameTakesTheFreeTimeAfterIt() {
        func named(_ start: Double, _ title: String) -> NEvent { NEvent(id: title, title: title, start: at(start), end: at(start + 0.5)) }
        let line = layout([named(12.5, "Lunch with Julia"), named(15.5, "Launch review"), named(17, "Conversation with Atlas")], now: 14.6)
        // It stays behind the present, and the line is no longer for it.
        #expect(line.notches[0].width > 110 && line.now.map { line.notches[0].maxX < $0 } == true)
        #expect(line.notches[2].width == EventLineLayout.nextWidth && line.width == 632)
        // The next one keeps its place, and a short name takes no more than it needs.
        let close = layout([named(15, "Review"), named(16, "Conversation with Atlas"), named(17, "Sales")], now: 14)
        #expect(close.notches[1].maxX < close.notches[2].x && close.notches[2].width < 90)
    }

    @Test func freeTimeIsOpenAndAWholeDayIsNotANotch() {
        let line = layout([event(0, 24, isAllDay: true), event(14, 15, kind: .free), event(16, 17, kind: .proposed)], now: 9)
        #expect(line.allDay == [0] && line.notches.map(\.index) == [1, 2] && line.notches.allSatisfy { $0.role == .open })
    }

    @Test func otherDaysHaveNoPresent() {
        let tomorrow = layout([event(10, 11, day: 1)], now: 10)
        #expect(tomorrow.now == nil && tomorrow.elapsed == 0 && tomorrow.notches[0].role == .next)
        let yesterday = layout([event(10, 11, day: -1)], now: 10)
        #expect(yesterday.now == nil && yesterday.elapsed == yesterday.width)
        #expect(EventLineLayout([], now: day, width: 632, calendar: calendar).notches.isEmpty)
    }

    @Test func strangeTimesStayOnTheLine() {
        let events = [event(23, 40), event(10, 10), NEvent(id: "x", title: "x", start: at(12), end: at(11)), event(0, 0.1)]
        for width: CGFloat in [0, 100, 632] {
            let line = layout(events, now: 10, width: width)
            #expect(line.width.isFinite && line.width < 6000)
            #expect(line.notches.allSatisfy { $0.x.isFinite && $0.width > 0 && $0.maxX <= line.width + 1 })
        }
    }

    @Test func everyNotchCanBeReachedWithAnotherOneOpen() {
        let line = layout([event(10, 10.5), event(11, 11.5), event(15, 16)], now: 9.5)
        // A short one that is next does not take the place of what follows it.
        #expect(line.notches.map(\.lane) == [0, 0, 0])
        for notch in line.notches {
            let middle = CGPoint(x: notch.x + notch.width / 2, y: notch.top + 20)
            #expect(line.notch(at: middle, open: nil) == notch.index)
            #expect(line.notch(at: middle, open: 0) == notch.index)
        }
        // The buttons at its foot are part of the open one, whatever hangs behind.
        let open = line.openFrame(of: line.notches[0])
        #expect(line.notch(at: CGPoint(x: open.maxX - 10, y: open.maxY - 10), open: 0) == 0)
        #expect(open.minX >= 0 && open.maxX <= line.width && line.notch(at: CGPoint(x: 600, y: 400), open: 0) == nil)
    }

    @Test func aNightShiftDoesNotTakeTheDay() {
        let line = layout([event(22, 31, day: -1), event(10, 11), event(20, 21)], now: 14)
        #expect(line.now != nil && line.notches.map(\.role) == [.past, .past, .next])
        #expect(line.position(of: at(20)) + 1 == line.notches[2].x)
        // The evening before can be asked for.
        let before = EventLineLayout([event(22, 31, day: -1)], day: at(0, day: -1), now: at(14), width: 632, calendar: calendar)
        #expect(before.now == nil && before.start < at(22, day: -1))
    }

    // MARK: Days

    private func days(_ events: [NEvent], now: Double = 12) -> [DayLinesLayout.Day] {
        DayLinesLayout(events, now: at(now), calendar: calendar).days
    }

    private func numbers(_ days: [DayLinesLayout.Day]) -> [Int] { days.map { calendar.component(.day, from: $0.date) } }

    @Test func aTripIsOnEveryDayOfIt() {
        // Monday to Wednesday, as Google says it, as Apple says it, and at hours.
        for trip in [event(0, 72, day: 3, isAllDay: true), event(0, 71.99, day: 3, isAllDay: true), event(8, 66, day: 3)] {
            let days = days([event(10, 11), event(9, 10, day: 4), trip])
            #expect(numbers(days) == [15, 18, 19, 20] && days.map(\.events) == [[0], [2], [2, 1], [2]])
            #expect(days.dropFirst().allSatisfy { $0.marks.first == .init(index: 2, start: 0, end: 1) })
        }
        #expect(days([event(0, 24, isAllDay: true)]).map(\.events) == [[0]] && days([event(0, 0, isAllDay: true)]).map(\.events) == [[0]])
    }

    @Test func aLongLeaveIsOnlyOnTheDaysThatMatter() {
        let leave = event(0, 24 * 200, day: -60, isAllDay: true)
        #expect(numbers(days([leave])) == [15])
        let week = days([leave, event(10, 11, day: 3)])
        #expect(numbers(week) == [15, 18] && week.map(\.events) == [[0], [0, 1]])
        #expect(days([event(0, 24 * 200, day: 3, isAllDay: true)]).map(\.events) == [[0]])
    }

    @Test func freeTimesAreNotEvents() {
        let events = [event(9, 10, kind: .free), event(11, 12, kind: .free), event(14, 15)]
        func summary(_ indices: [Int]) -> String? { DayLinesLayout(indices.map { events[$0] }, now: day, calendar: calendar).days.first?.summary(of: indices.map { events[$0] }) }
        #expect(summary([0]) == L("1 horário livre", "1 free slot") && summary([0, 1]) == L("2 horários livres", "2 free slots"))
        #expect(summary([0, 1, 2]) == "14.0" && summary([2, 2]) == L("2 eventos", "2 events"))
    }

    @Test func daysShowTheFreeOnesBetween() {
        // Friday, Monday and Wednesday: Tuesday is free, and nobody asks about the weekend.
        let days = DayLinesLayout([event(10, 11), event(14, 16, day: 3), event(0, 24, day: 5, isAllDay: true)], now: at(12), calendar: calendar).days
        #expect(days.map { calendar.component(.day, from: $0.date) } == [15, 18, 19, 20])
        #expect(days.map(\.events) == [[0], [1], [], [2]] && days.map(\.isToday) == [true, false, false, false])
        #expect(days[0].now == 0.3 && days[1].now == nil && days[3].marks == [.init(index: 2, start: 0, end: 1)])
    }

    @Test func farDaysAreNotFilledIn() {
        let days = DayLinesLayout([event(6.5, 7), event(20, 22, day: 30)], now: at(12), calendar: calendar).days
        #expect(days.count == 2 && days.flatMap(\.marks).allSatisfy { (0...1).contains($0.start) && (0...1).contains($0.end) })
        #expect(DayLinesLayout([], now: day, calendar: calendar).days.isEmpty)
    }

    // MARK: Colours and calls

    @Test(arguments: ["#000000", "#FFFFFF", "#D50000", "#0B8043", "#F6BF26", "#3F51B5", "red", ""])
    func textCanBeReadOnAnyColour(_ hex: String) {
        let paint = EventPaint(hex: hex)
        #expect(paint.ink.contrast(on: paint.solid) >= 4.5)
        #expect(paint.tint.contrast(on: NColorValue(white: 0)) >= 4.5)
    }

    @Test func callsAreKnownByTheirAddress() throws {
        func service(_ address: String) throws -> String? { CallService.of(try #require(URL(string: address)))?.id }
        #expect(try service("https://meet.google.com/a") == "google-meet" && service("https://acme.zoom.us/j/1") == "zoom")
        #expect(try service("https://teams.microsoft.com/l/1") == "teams" && service("https://notzoom.us/j/1") == nil)
        #expect(try service("https://zoom.us.evil.test/") == nil)
    }

    @Test func eventsFromTheCalendar() {
        let event = NEvent(CalendarEvent(id: "1", title: "A", start: day, end: day, calendarName: "", location: "https://zoom.us/j/1"))
        #expect(event.place == nil && event.calendar == nil && event.kind == .event)
        #expect(NEvent(id: "1", title: "A", start: at(2), end: at(1)).end == at(2))
    }
}
