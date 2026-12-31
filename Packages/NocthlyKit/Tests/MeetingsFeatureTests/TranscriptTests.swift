import Foundation
import NocthlyCore
import Testing
@testable import MeetingsFeature

extension MeetingsFeatureSuite {
    @Suite struct TranscriptTests {
        @Test func namesAppearWhenTheSpeakerChanges() {
            let rows = TranscriptRow.build(segments: [
                Sample.line("a", at: 0), Sample.line("b", at: 6), Sample.line("c", at: 12, source: .me), Sample.line("d", at: 18, by: "Theo"),
                Sample.line("e", at: 90, by: "Theo"),
            ], shots: [])
            #expect(rows.map(\.startsTurn) == [true, false, true, true, true])
            #expect(rows.map(\.speaker) == [.named("Marina"), .named("Marina"), .me, .named("Theo"), .named("Theo")])
        }

        @Test func voicesAreInTheOrderTheyWereHeard() {
            let rows = TranscriptRow.build(segments: [
                Sample.line("a", at: 0, by: "Theo"), Sample.line("b", at: 6, source: .me), Sample.line("c", at: 12), Sample.line("d", at: 18, by: "Theo"),
            ], shots: [MeetingShot(fileName: "a.png", time: 7)])
            #expect(TranscriptRow.voices(in: rows) == ["Theo", "Marina"])
        }

        @Test func aLongTalkGetsANewMinute() {
            let lines = stride(from: 0.0, through: 300, by: 10).map { Sample.line("\($0)", at: $0) }
            let marks = TranscriptRow.build(segments: lines, shots: []).filter(\.startsTurn).map(\.time)
            #expect(marks == [0, 160])
        }

        @Test func imagesSitWhereTheyWereShownAndInterruptNobody() {
            let shot = MeetingShot(fileName: "a.png", time: 7), last = MeetingShot(fileName: "b.png", time: 99)
            let rows = TranscriptRow.build(segments: [Sample.line("a", at: 0), Sample.line("b", at: 8)], shots: [last, shot])
            #expect(rows.map(\.time) == [0, 7, 8, 99])
            #expect(rows[1].content == .shot(shot))
            #expect(rows.map(\.startsTurn) == [true, false, false, false])
        }

        @Test func aMinuteFindsItsRow() {
            let rows = TranscriptRow.build(segments: [Sample.line("a", at: 10.4), Sample.line("b", at: 20.9), Sample.line("c", at: 30)], shots: [])
            #expect(TranscriptRow.row(at: 20, in: rows)?.id == rows[1].id)
            #expect(TranscriptRow.row(at: 0, in: rows)?.id == rows[0].id)
            #expect(TranscriptRow.row(at: 500, in: rows)?.id == rows[2].id)
            #expect(TranscriptRow.row(at: 5, in: []) == nil)
        }

        @Test func itFollowsOnlyAtTheEnd() {
            func extent(_ offset: CGFloat, content: CGFloat = 1000) -> FollowTracker.Extent { .init(offset: offset, content: content, container: 300) }
            var tracker = FollowTracker()
            // New text pushes the end away without the person moving.
            tracker.moved(from: extent(700), to: extent(700, content: 1100), isAnimating: false)
            #expect(tracker.isFollowing)
            tracker.moved(from: extent(800, content: 1100), to: extent(600, content: 1100), isAnimating: false)
            #expect(!tracker.isFollowing)
            tracker.moved(from: extent(600, content: 1100), to: extent(600, content: 1200), isAnimating: false)
            #expect(!tracker.isFollowing)
            tracker.moved(from: extent(600, content: 1200), to: extent(890, content: 1200), isAnimating: false)
            #expect(tracker.isFollowing)
        }

        @Test func unfinishedTextContinuesTheTurn() {
            let last = TranscriptRow.build(segments: [Sample.line("a", at: 0)], shots: []).last
            let drafts = LiveMeetingModel.drafts([.others: " e então ", .me: "sim"], after: last)
            #expect(drafts.first { $0.source == .others }?.text == "e então")
            #expect(LiveMeetingModel.drafts([.others: "e então"], after: last).map(\.startsTurn) == [false])
            #expect(LiveMeetingModel.drafts([.me: "sim"], after: last).map(\.startsTurn) == [true])
            #expect(LiveMeetingModel.drafts([.me: "  "], after: last).isEmpty)
        }
    }

    @Suite struct CalledNameTests {
        private func found(_ text: String, _ names: String...) -> [String] { CalledName.ranges(of: names, in: text).map { String(text[$0]) } }

        @Test func onlyWholeWordsCount() {
            #expect(found("Ana, a banana da ANA é sua?", "Ana") == ["Ana", "ANA"])
            #expect(found("André, você viu?", "andre") == ["André"])
            #expect(found("Nada aqui", "Ana").isEmpty)
        }

        @Test func overlappingNamesAreOne() { #expect(found("Oi, Ana Paula", "Ana Paula", "Ana") == ["Ana Paula"]) }

        @Test func theFirstNameAndTheOthersFromTheSettings() {
            var settings = AppSettings()
            #expect(CalledName.names(in: settings).isEmpty)
            settings.general.userName = "Alex Moura Lima"
            settings.general.userAliases = ["Lex"]
            #expect(CalledName.names(in: settings) == ["Alex", "Lex"])
        }
    }

    @Suite struct SummaryReadingTests {
        private let tasks = [MeetingInsight(kind: .actionItem, text: "Gravar o vídeo de demonstração", time: 0)]

        @Test func theListTheColumnAlreadyHasIsNotRepeated() {
            let summary = "## Resumo\nTudo certo.\n\n## Tarefas\n- Você: gravar o vídeo de demonstração\n\n## Perguntas em aberto\n- Quem fala?"
            #expect(SummaryReading.text(summary, beside: tasks) == "Tudo certo.\n\n## Perguntas em aberto\n- Quem fala?")
        }

        @Test func whatOnlyTheSummaryKnowsStays() {
            let summary = "## Action items\n- Record the demo video\n- Call the bank about the contract"
            #expect(SummaryReading.text(summary, beside: tasks) == summary)
            #expect(SummaryReading.text(summary, beside: []) == summary)
        }

        @Test func aSummaryWithoutHeadingsIsAsWritten() { #expect(SummaryReading.text("  Just text.\n", beside: tasks) == "Just text.") }
    }

    @Suite struct SpokenAnswerTests {
        @Test func minutesAndMarkdownAreNotSaidOutLoud() {
            let answer = SpokenAnswer("Ficou em **0,8%** [23:58, 24:10], abaixo da [meta](https://example.com) [23:58].")
            #expect(answer.text == "Ficou em 0,8%, abaixo da meta.")
            #expect(answer.minutes == [1438, 1450])
        }
    }

    @Suite struct MarkdownTests {
        private var record: MeetingRecord {
            var meeting = Sample.meeting("Beta\nreview", ago: 90_000, length: 3120, summary: "## Resumo\nTudo certo.\n")
            meeting.attendees = ["Marina", "Theo"]
            return MeetingRecord(
                meeting: meeting,
                segments: [Sample.line("Oi.", at: 2), Sample.line("Vamos lá.", at: 8), Sample.line("Pronto.", at: 65, source: .me)],
                insights: [
                    MeetingInsight(kind: .decision, text: "Lançar na quinta", time: 60),
                    MeetingInsight(kind: .actionItem, text: "Gravar o vídeo", owner: "Você", time: 30, isDone: true),
                    MeetingInsight(kind: .actionItem, text: "Revisar preços", time: 12),
                    MeetingInsight(kind: .mention, text: "Qual a taxa?", detail: "0,8%", time: 62),
                ]
            )
        }

        @Test func theDocumentHasEverything() {
            let text = inLanguage(.portuguese) { MeetingMarkdown.document(record, clock: Sample.clock) }
            #expect(text.hasPrefix("# Beta review\n\nOntem, "))
            #expect(text.contains("9:42 · 52 min · Zoom · Marina, Theo\n\n## Resumo\nTudo certo.\n\n## Insights"))
            #expect(text.contains("### Tarefas\n- [ ] Revisar preços (00:12)\n- [x] Gravar o vídeo (Você, 00:30)"))
            #expect(text.contains("### Decisões\n- Lançar na quinta (01:00)"))
            #expect(text.contains("- Qual a taxa? (01:02)\n  0,8%"))
            #expect(text.hasSuffix("## Transcrição\n\n**Marina** (00:02)\nOi. Vamos lá.\n\n**Você** (01:05)\nPronto.\n"))
        }

        @Test func emptyPartsAreLeftOut() {
            let text = inLanguage(.english) { MeetingMarkdown.document(MeetingRecord(meeting: Sample.meeting("Quick")), clock: Sample.clock) }
            #expect(!text.contains("##"))
        }

        @Test func insightsFollowTheOrderOfTheScreen() {
            let insights = record.insights
            #expect(InsightGroup.build(insights).map(\.kind) == [.actionItem, .decision, .mention])
        }

        @Test func whatWasPutAsideIsLeftOut() {
            var insights = record.insights
            for index in insights.indices { insights[index].isDone = true }
            // A task that is done is still a task, and an answered call was still a call.
            #expect(InsightGroup.build(insights).map(\.kind) == [.actionItem, .mention])
        }
    }
}
