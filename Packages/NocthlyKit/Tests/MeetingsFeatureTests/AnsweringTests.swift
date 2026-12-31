import Foundation
import NocthlyCore
import NocthlyDemo
import Testing
@testable import MeetingsFeature

extension MeetingsFeatureSuite {
    /// An answer is written until it ends, whatever is on the screen.
    @MainActor
    @Suite struct AnsweringTests {
        private struct Failure: LocalizedError { var errorDescription: String? { "No connection." } }

        private let notch = NotchModel()
        private let desk = MeetingsDesk()
        private let answer = HeldAnswer()
        private let control: RecordingControl
        private let services: AppServices
        private let record = MeetingRecord(meeting: Sample.meeting("One", ago: 7200))
        private var id: UUID { record.meeting.id }

        init() {
            control = RecordingControl(answers: { [answer] _ in answer.stream })
            var services = AppServices.demo()
            services.meetings = DemoMeetings([record])
            services.meetingControl = control
            self.services = services
        }

        /// The panel opens on a meeting.
        private func open() -> MeetingsModel {
            notch.send(.open(.meetings(meeting: id)))
            let model = MeetingsModel(services: services, notch: notch, settings: SettingsStore(fileURL: nil), clock: Sample.clock, desk: desk)
            model.receive(nil)
            return model
        }

        private func close(_ model: MeetingsModel) {
            notch.send(.close)
            model.leave()
        }

        private func isWriting() -> Bool { desk.ask(about: id, control: control).isWriting }

        @Test func anAnswerGoesOnWithThePanelClosed() async throws {
            desk.onAnswer = { [notch, services] answer in Task { await MeetingPeeks.announce(answer, services: services, in: notch) } }
            let model = open(), ask = desk.ask(about: id, control: control)
            ask.ask("What is left?")
            #expect(desk.activity == .answering(meeting: id))
            answer.write("Record")
            close(model)
            #expect(ask.isWriting && !answer.isCancelled.withLock { $0 })
            answer.finish("Record the **video** [23:21].")
            await eventually { !notch.state.peeks.isEmpty }
            #expect(desk.activity == nil)

            let notice = try #require(notch.state.peeks.first)
            #expect(notice.title == "What is left?" && notice.message == "Record the video." && notice.leadsWithMessage)
            #expect(notice.route == .meetings(meeting: id))
            // The meeting says it better than the notice.
            guard case .past(let past) = open().screen else {
                Issue.record("The meeting is not open")
                return
            }
            #expect(past.ask.latest?.answer == "Record the **video** [23:21]." && notch.state.peeks.isEmpty)
        }

        @Test func anotherScreenIsNotTheMeeting() async {
            desk.onAnswer = { [notch, services] answer in Task { await MeetingPeeks.announce(answer, services: services, in: notch) } }
            _ = open()
            desk.ask(about: id, control: control).ask("What is left?")
            notch.send(.open(.notes(note: nil)))
            answer.finish("The video.")
            await eventually { !notch.state.peeks.isEmpty }
        }

        @Test func whoeverSeesTheAnswerIsNotTold() async {
            var ended = 0
            desk.onAnswer = { [notch, services] answer in
                Task {
                    await MeetingPeeks.announce(answer, services: services, in: notch)
                    ended += 1
                }
            }
            _ = open()
            desk.ask(about: id, control: control).ask("What is left?")
            answer.finish("The video.")
            await eventually { ended == 1 }
            #expect(notch.state.peeks.isEmpty)
        }

        /// Erased in the settings while its answer was being written.
        @Test func nothingIsToldOfAMeetingThatIsGone() async throws {
            try await services.meetings.delete(id: id)
            let ask = desk.ask(about: id, control: control)
            ask.ask("What is left?")
            answer.finish("The video.")
            await eventually { !ask.isWriting }
            await MeetingPeeks.announce(EndedAnswer(meetingID: id, exchange: try #require(ask.latest)), services: services, in: notch)
            #expect(notch.state.peeks.isEmpty)
        }

        @Test func deletingAMeetingTakesItsNoticeAlong() async throws {
            let ask = desk.ask(about: id, control: control)
            ask.ask("What is left?")
            answer.finish("The video.")
            await eventually { !ask.isWriting }
            await MeetingPeeks.announce(EndedAnswer(meetingID: id, exchange: try #require(ask.latest)), services: services, in: notch)
            #expect(notch.state.peeks.count == 1)
            notch.send(.open(.meetings(meeting: nil)))
            let model = MeetingsModel(services: services, notch: notch, settings: SettingsStore(fileURL: nil), clock: Sample.clock, desk: desk)
            model.delete(record.meeting)
            #expect(notch.state.peeks.isEmpty)
        }

        @Test func aFailureSaysWhyAndLeadsBackToTheQuestion() async throws {
            desk.onAnswer = { [notch, services] answer in Task { await MeetingPeeks.announce(answer, services: services, in: notch) } }
            let model = open()
            desk.ask(about: id, control: control).ask("What is left?")
            close(model)
            answer.fail(Failure())
            await eventually { !notch.state.peeks.isEmpty }
            let notice = try #require(notch.state.peeks.first)
            #expect(notice.message == "No connection." && !notice.leadsWithMessage && notice.route == .meetings(meeting: id))
        }

        /// The three ways to end one, and none of them needs a notice.
        @Test(arguments: ["button", "deletion", "quitting"])
        func onlyThePersonStopsIt(_ way: String) async {
            var ended = 0
            desk.onAnswer = { _ in ended += 1 }
            let model = open(), ask = desk.ask(about: id, control: control)
            ask.ask("What is left?")
            answer.write("Record")
            await eventually { ask.latest?.answer == "Record" }
            switch way {
            case "button": ask.stop()
            case "deletion": model.delete(record.meeting)
            default: await desk.finishWork()
            }
            #expect(ask.latest?.state == .stopped && ask.latest?.answer == "Record")
            #expect(desk.activity == nil && ended == 0)
            await eventually { answer.isCancelled.withLock { $0 } }
        }

        /// The questions of a few meetings are kept, and one being answered is never the one to go.
        @Test func manyMeetingsLaterItIsStillThere() {
            desk.ask(about: id, control: control).ask("What is left?")
            for _ in 0..<20 { _ = desk.ask(about: UUID(), control: control) }
            #expect(isWriting())
        }

        /// More was asked before the notice was opened.
        @Test func theNoticeBringsItsAnswerToTheFront() async {
            let control = RecordingControl(answers: { question in
                AsyncThrowingStream {
                    $0.yield("About \(question)")
                    $0.finish()
                }
            })
            let ask = desk.ask(about: id, control: control)
            for question in ["one", "two"] {
                ask.ask(question)
                await eventually { !ask.isWriting }
            }
            ask.close()
            #expect(ask.latest == nil)
            desk.reveal(ask.exchanges[0].id, in: id)
            #expect(ask.latest?.question == "one" && ask.exchanges.map(\.question) == ["two", "one"])
        }

        @Test func theNoticeSaysHowALongAnswerBegins() {
            let answer = "## What is left\n\n- Record the video [23:21]\n1. Ask Theo\n\nThe rest is **done**."
            #expect(MeetingPeeks.opening(of: answer) == "Record the video Ask Theo The rest is done.")
            let long = MeetingPeeks.opening(of: String(repeating: "word ", count: 200))
            #expect(long.hasSuffix("word…") && long.count <= 321)
        }
    }
}
