import Foundation
import NocthlyCore
import NocthlyDemo
import Testing
@testable import MeetingsFeature

extension MeetingsFeatureSuite {
    @MainActor
    @Suite struct AskTests {
        private struct Failure: LocalizedError { var errorDescription: String? { "No connection" } }

        @Test func answersArriveInParts() async {
            let model = AskModel(meetingID: UUID(), control: RecordingControl { question in
                AsyncThrowingStream { continuation in
                    continuation.yield("About")
                    continuation.yield("About \(question)")
                    continuation.finish()
                }
            })
            model.draft = "  the date "
            model.ask()
            #expect(model.draft.isEmpty && model.isWriting && !model.canAsk)
            await eventually { model.exchanges.first?.state == .done }
            #expect(model.exchanges.first?.answer == "About the date")
        }

        @Test func stoppingKeepsWhatWasWritten() async {
            let model = AskModel(meetingID: UUID(), control: RecordingControl { _ in AsyncThrowingStream { $0.yield("Half an") } })
            model.ask("?")
            model.ask("not while writing")
            await eventually { model.exchanges.first?.answer == "Half an" }
            model.stop()
            #expect(model.exchanges.map(\.state) == [.stopped])
            #expect(model.exchanges.first?.answer == "Half an")
        }

        @Test func failuresCanBeRetried() async {
            let attempts = MutexBox(0)
            let model = AskModel(meetingID: UUID(), control: RecordingControl { _ in
                let attempt = attempts.withLock { count in
                    count += 1
                    return count
                }
                return AsyncThrowingStream { continuation in
                    if attempt > 1 { continuation.yield("Now it works") }
                    continuation.finish(throwing: attempt > 1 ? nil : Failure())
                }
            })
            model.ask("?")
            await eventually { model.exchanges.first?.state == .failed("No connection") }
            if let id = model.exchanges.first?.id { model.retry(id) }
            await eventually { model.exchanges.first?.state == .done }
            #expect(model.exchanges.map(\.answer) == ["Now it works"])
        }

        @Test func anEmptyAnswerIsAFailure() async {
            let model = AskModel(meetingID: UUID(), control: RecordingControl())
            model.ask("?")
            await eventually {
                if case .failed = model.exchanges.first?.state { true } else { false }
            }
        }
    }

    @MainActor
    @Suite struct LiveTests {
        private let services = AppServices.demo()

        private func model(_ live: LiveMeeting) -> LiveMeetingModel {
            LiveMeetingModel(live, services: services, desk: MeetingsDesk()) { _ in }
        }

        @Test func aCallWaitsForItsAnswerAndLeavesWhenDismissed() async {
            var live = Sample.live(DemoData.record)
            live.record.insights = [MeetingInsight(kind: .mention, text: "Rate?", time: 60)]
            let model = model(live)
            #expect(model.call?.answer == .searching)
            live.record.insights[0].detail = "0.8%"
            model.receive(live)
            #expect(model.call?.answer == .suggestion("0.8%"))
            await model.dismissCall()
            #expect(model.call == nil)
            // The service has not heard of it yet; it must not come back.
            model.receive(live)
            #expect(model.call == nil)
        }

        /// Also when the answer failed while the panel was closed, and nobody saw the notice.
        @Test func aCallWithoutAnAnswerIsNotWaitedFor() {
            var live = Sample.live(DemoData.record)
            let insight = MeetingInsight(kind: .mention, text: "Rate?", time: 60)
            live.record.insights = [insight]
            live.unanswered = [insight.id]
            guard case .unavailable(let reason) = model(live).call?.answer else {
                Issue.record("Still waiting")
                return
            }
            #expect(!reason.isEmpty)
        }

        @Test func theEndOnlyMovesWhenSomethingWasSaid() {
            var live = Sample.live(DemoData.record)
            let model = model(live)
            let tail = model.tail
            live.levels = [.me: 0.4, .others: 0.2]
            model.receive(live)
            #expect(model.tail == tail && model.levels.me == 0.4)
            live.volatile = [.others: "and"]
            model.receive(live)
            #expect(model.tail == tail + 1)
        }

        @Test func anotherMeetingIsIgnored() {
            let model = model(Sample.live(DemoData.record))
            model.receive(Sample.live(MeetingRecord(meeting: Sample.meeting("Other")), .finishing))
            #expect(model.status == .listening)
        }

        @Test func aFailureAfterTheEndIsNotRunning() {
            #expect(model(Sample.live(MeetingRecord(meeting: Sample.meeting(length: nil)), .failed(message: ""))).isRunning)
            #expect(!model(Sample.live(MeetingRecord(meeting: Sample.meeting()), .failed(message: ""))).isRunning)
        }
    }

    @MainActor
    @Suite struct PastTests {
        private func past(_ record: MeetingRecord, desk: MeetingsDesk = MeetingsDesk()) -> (PastMeetingModel, DemoMeetings) {
            let meetings = DemoMeetings([record])
            var services = AppServices.demo()
            services.meetings = meetings
            return (PastMeetingModel(meetingID: record.meeting.id, services: services, desk: desk) { _ in }, meetings)
        }

        private var spoken: MeetingRecord {
            MeetingRecord(
                meeting: Sample.meeting("Review", summary: "Fine."),
                segments: [Sample.line("the beta", at: 0), Sample.line("the date", at: 70), Sample.line("beta again", at: 140)]
            )
        }

        @Test func aSearchedMomentOpensInTheTranscript() async {
            let desk = MeetingsDesk(), record = spoken
            desk.open(MeetingsDesk.Target(meetingID: record.meeting.id, time: 140, query: "beta"), in: NotchModel())
            let (model, _) = past(record, desk: desk)
            await model.load()
            #expect(model.tab == .transcript && model.query == "beta")
            #expect(model.matches.count == 2 && model.currentMatch == 1)
            #expect(model.destination?.rowID == record.segments[2].id)
        }

        @Test func matchesGoAround() async {
            let (model, _) = past(spoken)
            await model.load()
            model.query = "beta"
            #expect(model.currentMatch == 0)
            model.moveMatch(by: -1)
            #expect(model.currentMatch == 1)
            model.moveMatch(by: 1)
            #expect(model.currentMatch == 0)
            model.query = "nothing"
            #expect(model.currentMatch == nil && model.matches.isEmpty)
        }

        @Test func editsAreSavedOrThrownAway() async {
            let (model, meetings) = past(spoken)
            await model.load()
            model.beginEditing()
            model.draft = "Better."
            #expect(model.hasUnsavedEdits)
            model.cancelEditing()
            await model.saveDraft()
            #expect(meetings.record(id: model.meetingID)?.meeting.summary == "Fine.")
            model.beginEditing()
            #expect(model.draft == "Fine.")
            model.draft = "Better."
            await model.saveDraft()
            #expect(!model.isEditing)
            #expect(meetings.record(id: model.meetingID)?.meeting.summary == "Better.")
        }

        @Test func aDeletedMeetingSaysSo() async {
            let (model, meetings) = past(spoken)
            meetings.delete(id: model.meetingID)
            await model.load()
            #expect(model.phase == .missing)
        }

        @Test func emptyTitlesAreRefused() async {
            let (model, _) = past(spoken)
            await model.load()
            await model.rename("   ")
            #expect(model.meeting?.title == "Review")
            await model.rename(" Launch ")
            #expect(model.meeting?.title == "Launch")
        }
    }

    @MainActor
    @Suite struct ScreenTests {
        private let notch = NotchModel()
        private let desk = MeetingsDesk()
        private let meetings: DemoMeetings
        private let control = RecordingControl()
        private let records = [MeetingRecord(meeting: Sample.meeting("One", ago: 7200)), MeetingRecord(meeting: Sample.meeting("Two", ago: 90_000))]

        init() {
            meetings = DemoMeetings(records)
            notch.send(.open(.meetings(meeting: nil)))
        }

        private func model(after wait: TimeInterval = 0) -> MeetingsModel {
            var services = AppServices.demo()
            services.meetings = meetings
            services.meetingControl = control
            let clock = MeetingsClock.fixed(Sample.now.addingTimeInterval(wait))
            return MeetingsModel(services: services, notch: notch, settings: SettingsStore(fileURL: nil), clock: clock, desk: desk)
        }

        @Test func openingGoesToTheRunningMeetingAndBackToTheList() {
            let model = model(), live = Sample.live(DemoData.record)
            #expect(model.screen.id == "waiting")
            model.receive(live)
            #expect(model.screen.id == "live-\(DemoData.meetingID)")
            #expect(notch.state.route == .meetings(meeting: DemoData.meetingID))
            model.back()
            model.settle()
            #expect(model.screen.id == "list")
            model.receive(live)
            #expect(model.screen.id == "list")
        }

        @Test func aFinishedMeetingBecomesAPastOne() {
            let model = model()
            model.receive(Sample.live(DemoData.record))
            model.receive(nil)
            #expect(model.screen.id == "past-\(DemoData.meetingID)")
        }

        @Test func aRequestShowsTheConsentStepOnce() async {
            let model = model()
            model.receive(nil)
            desk.assist(MeetingStartRequest(), in: notch)
            model.settle()
            #expect(model.screen.id == "consent")
            await model.confirmConsent()
            #expect(model.screen.id == "consent" && control.starts.withLock { $0 }.isEmpty)
            model.cancelConsent()
            #expect(model.screen.id == "list")
        }

        /// Pasting the notice in the call closes the panel, and with it the model.
        @Test func theConsentStepIsStillThereAfterPastingTheNotice() {
            let request = MeetingStartRequest(call: DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom"))
            func screen(after wait: TimeInterval) -> MeetingsModel {
                let model = model(after: wait)
                model.receive(nil)
                return model
            }
            let first = screen(after: 0)
            first.ask(request)
            if case .consent(let consent) = first.screen { consent.hasToldParticipants = true }
            first.leave()

            let second = screen(after: 60)
            guard case .consent(let consent) = second.screen else {
                Issue.record("The question is gone")
                return
            }
            #expect(consent.form.request == request)
            // Only what is confirmed on the screen counts.
            #expect(!consent.canStart)
            #expect(screen(after: 3600).screen.id == "list")

            second.cancelConsent()
            #expect(second.screen.id == "list")
            #expect(screen(after: 61).screen.id == "list")
        }

        @Test func aRunningMeetingWinsOverANewRequest() {
            let model = model()
            model.receive(Sample.live(DemoData.record))
            model.back()
            model.settle()
            desk.assist(MeetingStartRequest(), in: notch)
            model.settle()
            #expect(model.screen.id == "live-\(DemoData.meetingID)")
        }

        @Test func deletingCanBeUndone() async {
            let model = model()
            model.receive(nil)
            await model.list.loadMeetings()
            model.delete(records[0].meeting)
            #expect(model.list.days.flatMap(\.meetings).map(\.title) == ["Two"])
            model.undoDeletion()
            model.toast = nil
            #expect(model.list.days.flatMap(\.meetings).map(\.title) == ["One", "Two"])
            #expect(meetings.record(id: records[0].meeting.id) != nil)
        }

        @Test func deletingHappensWhenTheChanceIsGone() async {
            let model = model()
            model.receive(nil)
            await model.list.loadMeetings()
            model.delete(records[0].meeting)
            #expect(meetings.record(id: records[0].meeting.id) != nil)
            model.toast = nil
            await eventually { meetings.record(id: records[0].meeting.id) == nil }
            // Leaving the area settles the second one too.
            model.delete(records[1].meeting)
            model.leave()
            await eventually { meetings.record(id: records[1].meeting.id) == nil }
        }

        @Test func deletingTheOpenMeetingReturnsToTheList() async {
            let model = model()
            model.receive(nil)
            model.open(records[0].meeting.id)
            model.settle()
            #expect(model.screen.id == "past-\(records[0].meeting.id)")
            model.delete(records[0].meeting)
            model.settle()
            #expect(model.screen.id == "list")
        }

        @Test func theKeyboardWalksTheList() async {
            let model = model()
            model.receive(nil)
            await model.list.loadMeetings()
            model.list.moveSelection(by: 1)
            model.list.moveSelection(by: 1)
            model.list.moveSelection(by: 1)
            #expect(model.list.selection == records[1].meeting.id)
            model.openSelection()
            #expect(notch.state.route == .meetings(meeting: records[1].meeting.id))
        }

        @Test func aQuestionGoesOnInTheAssistant() {
            let model = model()
            let exchange = AskModel.Exchange(id: UUID(), question: "And the budget?", answer: "Not discussed.", state: .done)
            model.continueInAssistant(exchange, about: records[0].meeting)
            let draft = model.services.handoff.draft
            #expect(draft?.text == "And the budget?" && draft?.sendsNow == false)
            #expect(draft?.context.notes.contains { $0.contains(records[0].meeting.id.uuidString) } == true)
            #expect(notch.state.route == .assistant(conversation: nil))
        }
    }

    @MainActor
    @Suite struct CompactTests {
        @Test func theClosedNotchOnlyMovesWhileListening() {
            let model = CompactModel()
            var live = Sample.live(DemoData.record)
            live.levels = [.me: 0.2, .others: 0.6]
            model.receive(live)
            #expect(model.level == 0.6 && model.isListening)
            live.status = .finishing
            model.receive(live)
            #expect(model.level == 0 && !model.isListening && model.meeting != nil)
            model.receive(nil)
            #expect(model.meeting == nil)
        }

        @Test func theClosedNotchSaysThatSomethingIsWrong() {
            let model = CompactModel()
            var live = Sample.live(MeetingRecord(meeting: Sample.meeting(length: nil)))
            model.receive(live)
            #expect(model.trouble == nil)
            live.warning = MeetingWarning("No microphone", permission: .microphone)
            model.receive(live)
            #expect(model.trouble == .warning && model.isListening)
            live.status = .failed(message: "It stopped")
            model.receive(live)
            #expect(model.trouble == .stopped && !model.isListening)
            model.receive(nil)
            #expect(model.trouble == nil)
        }
    }
}
