import Foundation
import NocthlyCore
import NocthlyDemo
@testable import NocthlyDesign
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
            await model.dismissFocus()
            #expect(model.focus == nil)
            // The service has not heard of it yet; it must not come back.
            model.receive(live)
            #expect(model.focus == nil)
            #expect(model.history.map(\.answer) == ["0.8%"])
        }

        @Test func theRightSideIsAboutWhatCameLast() async {
            var live = Sample.live(DemoData.record)
            live.record.meeting.startedAt = Date(timeIntervalSinceNow: -100)
            live.record.insights = [MeetingInsight(kind: .mention, text: "First?", detail: "Yes", time: 60)]
            let model = model(live)
            model.ask.ask("Anything else?")
            let asked = model.ask.exchanges.first?.id
            #expect(asked != nil && model.focus?.id == asked)
            let second = MeetingInsight(kind: .mention, text: "Second?", time: 90)
            live.record.insights.append(second)
            model.receive(live)
            #expect(model.focus?.id == second.id)
            #expect(model.history.map(\.question) == ["Anything else?", "First?"])
            // Putting the call away brings back the answer, and that one can be put away too.
            await model.dismissFocus()
            #expect(model.focus?.id == asked)
            await model.dismissFocus()
            #expect(model.history.count == 3)
        }

        @Test func findingsLeaveAndComeBack() async {
            var live = Sample.live(DemoData.record)
            live.record.insights = [
                MeetingInsight(kind: .actionItem, text: "Task", time: 10), MeetingInsight(kind: .decision, text: "Decision", time: 20),
                MeetingInsight(kind: .fact, text: "Fact", time: 30),
            ]
            var notices: [Notice] = []
            let model = LiveMeetingModel(live, services: services, desk: MeetingsDesk()) { notices.append($0) }
            #expect(model.found.map(\.text) == ["Decision", "Task"])
            await model.insights.setDone(true, for: live.record.insights[0].id)
            #expect(model.found.count == 2)
            for insight in model.found { await model.insights.dismiss(insight) }
            #expect(model.found.isEmpty)
            // The decision comes back, and the task stays away.
            notices.first?.undo?()
            await eventually { model.found.map(\.text) == ["Decision"] }
        }

        @Test func aReminderIsCreatedOnceItIsAllowed() async {
            var services = AppServices.demo()
            let reminders = LockedReminders()
            services.calendar = reminders
            services.permissions = reminders
            let task = MeetingInsight(kind: .actionItem, text: "Record the video", time: 10)
            var notices: [Notice] = []
            let model = InsightsModel(meetingID: UUID(), services: services, desk: MeetingsDesk()) { notices.append($0) }
            await model.remind(task, meetingTitle: "Review")
            #expect(!model.hasReminder(task.id) && notices.count == 1)
            notices.first?.item.action?()
            await eventually { model.hasReminder(task.id) }
            #expect(reminders.created.withLock { $0 } == ["Record the video"])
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

        @Test func imagesTurnedOnLaterRemindToTellTheOthers() async {
            let control = RecordingControl()
            var services = services
            services.meetingControl = control
            var live = Sample.live(DemoData.record)
            live.snapshots = .taking
            var notices = 0
            let model = LiveMeetingModel(live, services: services, desk: MeetingsDesk()) { _ in notices += 1 }
            await model.setSnapshots(false)
            #expect(notices == 0)
            live.snapshots = .off
            model.receive(live)
            await model.setSnapshots(true)
            #expect(notices == 1)
            #expect(control.snapshots.withLock { $0 } == [false, true])
        }

        @Test func aRemovedImageDoesNotComeBackWithTheStream() async {
            let shots = [MeetingShot(fileName: "a.png", time: 5), MeetingShot(fileName: "b.png", time: 9)]
            var live = Sample.live(DemoData.record)
            live.record.shots = shots
            let meetings = DemoMeetings([live.record])
            var services = services
            services.meetings = meetings
            var notice: Notice?
            let model = LiveMeetingModel(live, services: services, desk: MeetingsDesk()) { notice = $0 }
            func shown() -> [UUID] { model.rows.filter { $0.speaker == nil }.map(\.id) }
            #expect(shown() == shots.map(\.id))

            model.shots.show(shots[1].id)
            model.shots.remove(shots[1].id)
            // The one beside it takes its place on screen.
            #expect(model.shots.current == shots[0] && shown() == [shots[0].id])
            live.record.shots.append(MeetingShot(fileName: "c.png", time: 12))
            model.receive(live)
            #expect(!shown().contains(shots[1].id) && shown().count == 2)
            notice?.undo?()
            #expect(shown().count == 3)
            model.shots.remove(shots[1].id)
            // The file stays until the chance to undo is gone.
            #expect(meetings.record(id: model.meetingID)?.shots.count == 2)
            notice?.onLeave?()
            await eventually { meetings.record(id: model.meetingID)?.shots.map(\.id) == [shots[0].id] }
        }

        @Test func goingBackLeavesTheImageThenTheStrip() {
            var live = Sample.live(DemoData.record)
            live.record.shots = [MeetingShot(fileName: "a.png", time: 5), MeetingShot(fileName: "b.png", time: 9)]
            let shots = model(live).shots
            shots.unfold()
            shots.show(live.record.shots[0].id)
            shots.move(by: 1)
            #expect(shots.current == live.record.shots[1])
            shots.move(by: 1)
            #expect(shots.position == 1)
            #expect(shots.stepBack() && shots.place == .strip)
            #expect(shots.stepBack() && shots.place == .folded)
            #expect(!shots.stepBack())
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

        @Test func wordsThatGoOnInALineAreShownInIt() throws {
            var live = Sample.live(DemoData.record)
            let last = try #require(live.record.segments.last)
            live.volatile = [last.source: "and then"]
            let model = model(live)
            #expect(model.endings.isEmpty && model.drafts.map(\.text) == ["and then"])
            live.continued = [last.source: last.id]
            model.receive(live)
            #expect(model.endings == [last.id: "and then"] && model.drafts.isEmpty)
            // Of a line that is not on screen.
            live.continued = [last.source: UUID()]
            model.receive(live)
            #expect(model.endings.isEmpty && model.drafts.map(\.text) == ["and then"])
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

        @Test func editsSaveThemselvesAndCanBeTakenBack() async {
            let record = spoken, meetings = DemoMeetings([record])
            var services = AppServices.demo()
            services.meetings = meetings
            var notices: [Notice] = []
            let model = PastMeetingModel(meetingID: record.meeting.id, services: services, desk: MeetingsDesk()) { notices.append($0) }
            func stored() -> String? { meetings.record(id: record.meeting.id)?.meeting.summary }
            await model.load()

            model.beginEditing()
            await model.finishEditing()
            #expect(!model.isEditing && notices.isEmpty)

            model.beginEditing()
            model.draft = "Bet"
            await model.saveDraft()
            #expect(stored() == "Bet" && model.isEditing)
            model.draft = "Better."
            await model.finishEditing()
            #expect(stored() == "Better." && !model.isEditing)
            notices.first?.undo?()
            await eventually { stored() == "Fine." }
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
            return MeetingsModel(services: services, notch: notch, settings: SettingsStore(fileURL: nil), clock: clock, desk: desk) { "Alex Moura" }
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
            #expect(control.starts.withLock { $0 }.isEmpty)
            model.cancelConsent()
            #expect(model.screen.id == "list" && control.starts.withLock { $0 }.isEmpty)
        }

        @Test func startingTakesTheNameOfTheMacWhenThereIsNone() async {
            let model = model(), general = \AppSettings.general.userName
            model.receive(nil)
            model.ask(MeetingStartRequest())
            #expect(model.settings.settings[keyPath: general].isEmpty)
            await model.confirmConsent()
            #expect(model.settings.settings[keyPath: general] == "Alex Moura")
            model.settings.settings[keyPath: general] = "Lex"
            model.back()
            model.settle()
            model.ask(MeetingStartRequest())
            await model.confirmConsent()
            #expect(model.settings.settings[keyPath: general] == "Lex")
        }

        /// macOS asks for the microphone over the panel, and the person may close it meanwhile.
        @Test func closingDuringTheQuestionOfTheMicrophoneWins() async {
            let model = model()
            model.receive(nil)
            model.ask(MeetingStartRequest())
            model.settle()
            control.whileStarting.withLock { [notch] in $0 = { await MainActor.run { notch.send(.close) } } }
            await model.confirmConsent()
            #expect(!notch.state.isExpanded)
            #expect(control.starts.withLock { $0.count } == 1)
            // Nor when the meeting it started arrives.
            model.receive(Sample.live(DemoData.record))
            #expect(!notch.state.isExpanded)

            // Opened again, by the person or because it was only folded away for the question, it is on the meeting.
            notch.send(.open(.meetings(meeting: nil)))
            let next = self.model()
            next.receive(Sample.live(DemoData.record))
            #expect(next.screen.id == "live-\(DemoData.meetingID)")
        }

        @Test func leavingTheAppFinishesTheDeletions() async throws {
            let model = model(), first = records[0].meeting, second = records[1].meeting
            model.receive(nil)
            model.delete(first)
            await desk.finishWork()
            #expect(try await meetings.record(id: first.id) == nil)

            // Undone is undone, and there is nothing else to finish.
            model.delete(second)
            model.notice?.undo?()
            await desk.finishWork()
            #expect(try await meetings.record(id: second.id) != nil)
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
            first.leave()

            let second = screen(after: 60)
            guard case .consent(let consent) = second.screen else {
                Issue.record("The question is gone")
                return
            }
            #expect(consent.form.request == request)
            #expect(control.starts.withLock { $0 }.isEmpty)
            #expect(screen(after: 3600).screen.id == "list")

            second.cancelConsent()
            #expect(second.screen.id == "list")
            #expect(screen(after: 61).screen.id == "list")
        }

        /// The notice in the chat says what was chosen, so coming back may not change it.
        @Test func theImagesStayOffAfterPastingTheNotice() async {
            let call = DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom")
            func consent(after wait: TimeInterval, ask request: MeetingStartRequest? = nil) -> (MeetingsModel, ConsentModel?) {
                let model = model(after: wait)
                model.receive(nil)
                if let request { model.ask(request) }
                guard case .consent(let consent) = model.screen else { return (model, nil) }
                return (model, consent)
            }
            let (first, chosen) = consent(after: 0, ask: MeetingStartRequest(call: call))
            chosen?.keepsImages = false
            chosen?.noticeLanguage = chosen?.noticeLanguage == .english ? .portuguese : .english
            let pasted = chosen?.notice
            first.leave()

            // Whether the area just opens again or the notice of the call is what opens it.
            #expect(consent(after: 60).1?.notice == pasted)
            let (second, back) = consent(after: 90, ask: MeetingStartRequest(call: call))
            #expect(back?.keepsImages == false && back?.notice == pasted)
            await second.confirmConsent()
            #expect(control.snapshots.withLock { $0 } == [false])

            // Only for that meeting.
            second.back()
            #expect(consent(after: 120, ask: MeetingStartRequest(call: call)).1?.keepsImages == true)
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
            #expect(model.list.groups.flatMap(\.meetings).map(\.title) == ["Two"])
            model.notice?.undo?()
            model.toast = nil
            #expect(model.list.groups.flatMap(\.meetings).map(\.title) == ["One", "Two"])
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

        @Test func deletingASecondOneSettlesTheFirst() async {
            let model = model()
            model.receive(nil)
            await model.list.loadMeetings()
            model.delete(records[0].meeting)
            model.delete(records[1].meeting)
            await eventually { meetings.record(id: records[0].meeting.id) == nil }
            #expect(meetings.record(id: records[1].meeting.id) != nil)
        }

        @Test func goingInIsDeeperThanTheList() {
            let model = model()
            #expect(model.depth == 0)
            model.receive(nil)
            #expect(model.depth == 0)
            model.ask(MeetingStartRequest())
            #expect(model.depth == 1)
            model.cancelConsent()
            model.open(records[0].meeting.id)
            model.settle()
            #expect(model.depth == 1)
        }

        @Test func aPickedEventBecomesTheSubject() async {
            var services = AppServices.demo()
            var next = Sample.event("next", in: 10)
            next.joinURL = URL(string: "https://zoom.us/j/1")
            let events = [next, Sample.event("lunch", in: 90)]
            services.calendar = DemoCalendar(events)
            let list = MeetingListModel(services: services, clock: Sample.clock)
            await list.loadAgenda()
            #expect(list.subject(of: list.day)?.title == "next" && !list.hasPicked)
            list.pick(events[1])
            #expect(list.subject(of: list.day)?.title == "lunch" && list.hasPicked)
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
