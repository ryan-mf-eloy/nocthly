import Foundation
import NocthlyCore
import Testing
@testable import MeetingsFeature

extension MeetingsFeatureSuite {
    @Suite struct TextTests {
        @Test(arguments: [(0, "00:00"), (59.9, "00:59"), (754, "12:34"), (3754, "1:02:34"), (-5, "00:00"), (.infinity, "00:00")])
        func stampsAreCompact(time: TimeInterval, text: String) { #expect(MeetingText.stamp(time) == text) }

        @Test func stampsReadBack() {
            for time in [0, 59, 754, 3754, 36_000] as [TimeInterval] { #expect(MeetingText.seconds(from: MeetingText.stamp(time)) == time) }
            for text in ["", "12", "12:3x", "12:60", "1:2:3:4", ":30"] { #expect(MeetingText.seconds(from: text) == nil) }
        }

        @Test(arguments: [(10, "1 min"), (1680, "28 min"), (3570, "1 h"), (3900, "1 h 05"), (5400, "1 h 30")])
        func durationsAreRounded(interval: TimeInterval, text: String) { #expect(MeetingText.duration(interval) == text) }

        @Test func aLineSaysWhenInAWord() {
            func when(_ days: Double) -> String { MeetingText.when(Sample.now.addingTimeInterval(days * 86_400), clock: Sample.clock) }
            inLanguage(.portuguese) { #expect([when(0), when(-1), when(-4), when(-8)] == ["10:42", "ontem", "seg", "7 jan"]) }
            inLanguage(.english) { #expect([when(-1), when(-4), when(-8)] == ["yesterday", "Mon", "Jan 7"]) }
        }

        @Test func theWaitIsCountedUntilItBegins() {
            func wait(_ minutes: Double) -> String? { MeetingText.wait(for: Sample.event("", in: minutes), clock: Sample.clock) }
            inLanguage(.portuguese) {
                #expect([wait(11.4), wait(135), wait(0), wait(-10), wait(1440)] == ["em 12 min", "em 2 h 15", "agora", "agora", "amanhã"])
                #expect(wait(-40) == nil)
            }
        }

        @Test func theHourIsApartFromItsPeriod() {
            let time = Sample.now.addingTimeInterval(5 * 3600)
            #expect(inLanguage(.portuguese) { MeetingText.timeParts(time, clock: Sample.clock) } == ("15:42", ""))
            #expect(inLanguage(.english) { MeetingText.timeParts(time, clock: Sample.clock) } == ("3:42", "PM"))
        }

        @Test func daysHaveNamesInBothLanguages() {
            let clock = Sample.clock
            func day(_ days: Double) -> String { MeetingText.day(Sample.now.addingTimeInterval(days * 86_400), clock: clock) }
            inLanguage(.portuguese) {
                #expect([day(0), day(-1), day(1)] == ["Hoje", "Ontem", "Amanhã"])
                #expect(day(-3) == "Terça-feira, 12 de janeiro")
                #expect(day(-40).contains("2026"))
            }
            inLanguage(.english) {
                #expect([day(0), day(-1), day(1)] == ["Today", "Yesterday", "Tomorrow"])
                #expect(day(-3) == "Tuesday, January 12")
            }
        }

        @Test func daysFollowTheCalendarAndNotTwentyFourHours() {
            // 23:50 of the previous day is less than eleven hours ago and still yesterday.
            let late = Sample.now.addingTimeInterval(-(10 * 60 + 52) * 60)
            inLanguage(.english) { #expect(MeetingText.day(late, clock: Sample.clock) == "Yesterday") }
        }

        @Test func emptyTitlesHaveAName() {
            inLanguage(.english) {
                #expect(MeetingText.title(of: Sample.meeting("  ")) == "Untitled meeting")
            }
        }
    }

    @Suite struct ListTests {
        @Test func theLastWeekIsTogetherAndTheRestByMonth() {
            let meetings = [
                Sample.meeting("a", ago: 3600), Sample.meeting("b", ago: 90_000), Sample.meeting("c", ago: 6 * 86_400),
                Sample.meeting("d", ago: 8 * 86_400), Sample.meeting("e", ago: 40 * 86_400),
            ]
            let groups = inLanguage(.english) { MeetingGroup.build(meetings.shuffled(), clock: Sample.clock) }
            #expect(groups.map { $0.meetings.map(\.title) } == [["a", "b", "c"], ["d"], ["e"]])
            #expect(groups.map(\.title) == ["Earlier", "January", "December 2026"])
        }

        @Test func aLineTellsWhatIsLeftToDoFirst() {
            var record = MeetingRecord(meeting: Sample.meeting(), segments: [Sample.line("", at: 0), Sample.line("", at: 9), Sample.line("", at: 20, by: "Theo")])
            func telling() -> String { inLanguage(.english) { MeetingDigest.telling(MeetingDigest(record), of: record.meeting) } }
            #expect(telling() == "30 min")
            record.insights = [MeetingInsight(kind: .decision, text: "", time: 0), MeetingInsight(kind: .decision, text: "", time: 0)]
            #expect(telling() == "2 decisions")
            record.insights.append(MeetingInsight(kind: .actionItem, text: "", time: 0))
            #expect(telling() == "1 task")
            record.insights[2].isDone = true
            #expect(telling() == "2 decisions")
            // Nobody was invited, so the voices with a name are the people.
            #expect(MeetingDigest(record).people == ["Marina", "Theo"])
        }

        private let events = [
            Sample.event("over", in: -60), Sample.event("on", in: -10), Sample.event("later", in: 120),
            Sample.event("holiday", in: -600, lasting: 1440, isAllDay: true), Sample.event("tomorrow", in: 1440), Sample.event("far", in: 2880),
        ]

        @Test func theDayIsTodayUntilNothingIsLeft() {
            #expect(AgendaDay.next(events.reversed(), clock: Sample.clock)?.events.map(\.title) == ["on", "later"])
            #expect(AgendaDay.next(events.filter { $0.start > Sample.now.addingTimeInterval(80_000) }, clock: Sample.clock)?.events.map(\.title) == ["tomorrow"])
            #expect(AgendaDay.next([], clock: Sample.clock) == nil)
        }

        @Test func theSubjectIsTheNextThingToAttend() {
            func meeting(_ title: String, in minutes: Double) -> CalendarEvent {
                var event = Sample.event(title, in: minutes)
                event.attendees = ["Theo"]
                return event
            }
            func subject(_ events: CalendarEvent...) -> String? { AgendaDay(id: Sample.now, events: events).subject(at: Sample.now)?.title }
            #expect(subject(Sample.event("lunch", in: 5), meeting("sales", in: 60)) == "sales")
            #expect(subject(meeting("on", in: -20), meeting("next", in: 8)) == "next")
            #expect(subject(meeting("on", in: -20), meeting("next", in: 80)) == "on")
            #expect(subject(Sample.event("lunch", in: 5)) == nil)
        }

        @Test func eventsGetCloser() {
            #expect(EventMoment(Sample.event("", in: 40), at: Sample.now) == .later)
            #expect(EventMoment(Sample.event("", in: 4.2), at: Sample.now) == .soon)
            #expect(EventMoment(Sample.event("", in: 0), at: Sample.now) == .now)
            #expect(EventMoment(Sample.event("", in: -90), at: Sample.now) == .later)
        }
    }

    @Suite struct DayLineTests {
        private func line(_ events: [CalendarEvent], isToday: Bool = true) -> DayLine { DayLine(events: events, now: Sample.now, isToday: isToday, width: 600) }

        @Test func eventsHangWhereTheyAre() {
            let line = line([Sample.event("a", in: 0, lasting: 60), Sample.event("b", in: 150, lasting: 150)])
            #expect(line.now == 0)
            #expect(line.slots.map { $0.x.rounded() } == [0, 300])
            #expect(line.slots.map { $0.width.rounded() } == [114, 294])
        }

        @Test func nowIsInsideWhatIsGoingOn() { #expect(line([Sample.event("a", in: -60, lasting: 120), Sample.event("b", in: 180, lasting: 60)]).now == 120) }

        @Test func anotherDayHasNoNow() {
            let line = line([Sample.event("a", in: 1440)], isToday: false)
            #expect(line.now == nil && line.slots.map(\.x) == [0])
        }

        @Test(arguments: [3, 12, 40])
        func theyNeverOverlapNorLeave(count: Int) {
            let slots = line((0..<count).map { Sample.event("\($0)", in: Double($0 % 3) * 20, lasting: 400) }.sorted { $0.start < $1.start }).slots
            #expect(slots.count == count)
            for (left, right) in zip(slots, slots.dropFirst()) { #expect(left.x + left.width <= right.x + 0.01) }
            #expect((slots.first?.x ?? -1) >= 0 && (slots.last.map { $0.x + $0.width } ?? 0) <= 600.01)
        }
    }

    @Suite struct CallServiceTests {
        @Test(arguments: [
            ("https://us02web.zoom.us/j/1", "zoom"), ("https://meet.google.com/abc", "google-meet"), ("https://teams.live.com/x", "teams"),
            ("https://app.slack.com/huddle/1", "slack"), ("https://notzoom.us.example.com/zoom.us", nil), ("https://fakezoom.us/j/1", nil), ("https://meet.jit.si/a", nil),
        ] as [(String, String?)])
        func theAddressTellsTheService(address: String, id: String?) throws {
            #expect(CallService.id(url: try #require(URL(string: address))) == id)
        }

        @Test func soDoTheAppAndItsName() {
            #expect(CallService.id(of: DetectedMeeting(bundleID: "us.zoom.xos", appName: "")) == "zoom")
            #expect(CallService.id(of: DetectedMeeting(bundleID: "com.google.Chrome", appName: "Google Meet")) == "google-meet")
            #expect(CallService.id(of: Sample.meeting(app: "Microsoft Teams")) == "teams")
            #expect(CallService.id(of: Sample.meeting(app: "FaceTime")) == nil)
            let old = LiveMeeting(record: MeetingRecord(meeting: Sample.meeting(app: "")), status: .listening, app: "us.zoom.xos")
            #expect(CallService.id(of: old) == "zoom")
        }
    }

    @Suite struct SearchTests {
        @Test func wordsAreFoundWithoutAccentsOrCase() {
            let text = "A Reunião começou na região certa"
            let ranges = SearchHighlight.ranges(of: "REGIAO reuniao", in: text)
            #expect(ranges.map { String(text[$0]) } == ["Reunião", "região"])
            #expect(SearchHighlight.matches("reuniao certa", in: text))
            #expect(!SearchHighlight.matches("reuniao errada", in: text))
            #expect(!SearchHighlight.matches("  ", in: text))
        }

        @Test func overlappingWordsBecomeOneMark() {
            let text = "lançamento"
            #expect(SearchHighlight.ranges(of: "lança lançamento amen", in: text).map { String(text[$0]) } == ["lançamento"])
        }

        @Test func snippetsKeepTheMatchAndWholeWords() {
            let filler = String(repeating: "palavra ", count: 40)
            let snippet = SearchHighlight.snippet(of: filler + "orçamento aprovado " + filler, around: "orcamento")
            #expect(snippet.contains("orçamento"))
            #expect(snippet.hasPrefix("…palavra") && snippet.hasSuffix("palavra…"))
            #expect(snippet.count <= 152)
            #expect(SearchHighlight.snippet(of: "curto", around: "x") == "curto")
        }

        @Test func resultsJoinTitlesAndMoments() {
            let title = Sample.meeting("Beta review"), said = Sample.meeting("Weekly")
            let hits = (0..<5).map { (meeting: said, segment: Sample.line("beta \($0)", at: Double($0))) } + [(meeting: title, segment: Sample.line("the beta", at: 9))]
            let results = MeetingSearchResult.merge(query: "beta", meetings: [said, title], hits: hits)
            #expect(results.map(\.id) == [title.id, said.id])
            #expect(results.map(\.moments.count) == [1, 3])
            #expect(results.map(\.hiddenCount) == [0, 2])
        }
    }

    @Suite struct CitationTests {
        private func times(in text: String) -> [TimeInterval] {
            text.matches(of: /\((https:[^)]+)\)/).compactMap { URL(string: String($0.output.1)).flatMap(MinuteCitations.time) }
        }

        @Test func citedMinutesBecomeLinks() {
            let linked = MinuteCitations.linked("Ficou em 0,8% [23:58], como na semana 2 [1:02:03, 12:34].", duration: nil)
            #expect(times(in: linked) == [1438, 3723, 754])
            #expect(linked.contains("[23:58](https://"))
        }

        @Test func looseTimesOnlyCountInsideTheMeeting() {
            #expect(times(in: MinuteCitations.linked("Aos 12:34 decidiram adiar.", duration: 900)) == [754])
            #expect(times(in: MinuteCitations.linked("A gravação é às 14:30.", duration: 600)).isEmpty)
            #expect(times(in: MinuteCitations.linked("A gravação é às 14:30.", duration: nil)).isEmpty)
            // With brackets in the answer, the rest are times of day.
            #expect(times(in: MinuteCitations.linked("Às 10:00 falaram do beta [02:10].", duration: 3600)) == [130])
        }

        @Test func realLinksStayAsTheyAre() {
            let text = "Veja [12:34](https://example.com/a) e https://example.com/12:34"
            #expect(MinuteCitations.linked(text, duration: nil) == text)
            #expect(URL(string: "https://example.com/754").flatMap(MinuteCitations.time) == nil)
        }
    }

    @Suite struct SourceTests {
        @Test func sourcesNameTheirService() {
            let sources = AnswerSource.parse(["Notion: Métricas: beta", "Google Calendar: Revisão", "Linear", " ", "Linear"])
            #expect(sources.map(\.service) == ["Notion", "Google Calendar", "Linear"])
            #expect(sources.map(\.title) == ["Métricas: beta", "Revisão", "Linear"])
            #expect(sources.map(\.serviceID) == ["notion", "google-calendar", "linear"])
        }

        /// Written in the language of the day of the meeting, and read in the one of today.
        @Test func whatIsPartOfNocthlyHasItsOwnMark() {
            #expect(AnswerSource.parse(["Notas", "Notes", "Reuniões", "Agenda", "Calendar"]).map(\.serviceID) == ["notes", "notes", "meetings", "calendar", "calendar"])
        }
    }
}
