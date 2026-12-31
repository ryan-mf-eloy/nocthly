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

        @Test func minutesAreMarkedOnce() {
            let rows = TranscriptRow.build(segments: [Sample.line("a", at: 50), Sample.line("b", at: 56), Sample.line("c", at: 61), Sample.line("d", at: 67)], shots: [])
            #expect(rows.map(\.showsTime) == [true, false, true, false])
        }

        @Test func imagesSitWhereTheyWereTaken() {
            let shot = MeetingShot(fileName: "a.png", time: 7), last = MeetingShot(fileName: "b.png", time: 99)
            let rows = TranscriptRow.build(segments: [Sample.line("a", at: 0), Sample.line("b", at: 8)], shots: [last, shot])
            #expect(rows.map(\.time) == [0, 7, 8, 99])
            #expect(rows[1].content == .shot(shot))
            #expect(rows[2].startsTurn)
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
            #expect(InsightGroup.build(insights, leavingOut: insights[3].id).map(\.kind) == [.actionItem, .decision])
        }
    }
}
