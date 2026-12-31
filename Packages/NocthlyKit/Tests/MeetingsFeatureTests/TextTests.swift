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

        @Test func summaryLineIsPlainText() {
            #expect(MeetingText.firstLine(ofSummary: "## Resumo\n\n- [ ] **Marina** revisa a [página](https://example.com)\n") == "Marina revisa a página")
            #expect(MeetingText.firstLine(ofSummary: "# Só título\n---\n") == nil)
            #expect(MeetingText.firstLine(ofSummary: "Usar snake_case no nome") == "Usar snake_case no nome")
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
                #expect(MeetingText.appName(of: Sample.meeting(app: "")) == "On this Mac")
            }
        }
    }

    @Suite struct ListTests {
        @Test func meetingsAreGroupedByDay() {
            let meetings = [
                Sample.meeting("a", ago: 3600), Sample.meeting("b", ago: 90_000), Sample.meeting("c", ago: 7200), Sample.meeting("d", ago: 400_000),
            ]
            let days = inLanguage(.english) { MeetingDay.group(meetings, clock: Sample.clock) }
            #expect(days.map { $0.meetings.map(\.title) } == [["a", "c"], ["b"], ["d"]])
            #expect(days.prefix(2).map(\.title) == ["Today", "Yesterday"])
        }

        @Test func agendaShowsWhatIsAhead() {
            let events = [
                Sample.event("over", in: -60), Sample.event("on", in: -10), Sample.event("later", in: 120),
                Sample.event("holiday", in: -600, lasting: 1440, isAllDay: true), Sample.event("tomorrow", in: 1440), Sample.event("far", in: 2880),
            ]
            let days = inLanguage(.english) { AgendaDay.upcoming(events.reversed(), clock: Sample.clock) }
            #expect(days.map(\.title) == ["Today", "Tomorrow"])
            #expect(days.map { $0.events.map(\.title) } == [["on", "later"], ["tomorrow"]])
        }

        @Test func eventsGetCloser() {
            #expect(EventMoment(Sample.event("", in: 40), at: Sample.now) == .later)
            #expect(EventMoment(Sample.event("", in: 4.2), at: Sample.now) == .soon(minutes: 5))
            #expect(EventMoment(Sample.event("", in: 0), at: Sample.now) == .now)
            #expect(EventMoment(Sample.event("", in: -90), at: Sample.now) == .later)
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
    }
}
