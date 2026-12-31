import Foundation
import NocthlyCore
import NocthlyDemo
import Testing
@testable import MeetingsFeature

extension MeetingsFeatureSuite {
    @MainActor
    @Suite struct ConsentTests {
        private let call = DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom", title: "Review")
        private let control = RecordingControl()

        private func consent(_ request: MeetingStartRequest) -> ConsentModel {
            var services = AppServices.demo()
            services.meetingControl = control
            return ConsentModel(request: request, services: services, settings: AppSettings())
        }

        @Test func nothingStartsWithoutTheConfirmation() async {
            let model = consent(MeetingStartRequest(call: call))
            #expect(!model.canStart)
            #expect(await model.start() == nil)
            model.hasToldParticipants = true
            model.hasToldParticipants = false
            #expect(await model.start() == nil)
            #expect(control.starts.withLock { $0 }.isEmpty)
        }

        @Test func theConfirmationStartsWhatWasAsked() async {
            let event = Sample.event("Review", in: 0)
            let model = consent(MeetingStartRequest(call: call, event: event))
            model.hasToldParticipants = true
            #expect(await model.start() != nil)
            #expect(control.starts.withLock { $0 } == [RecordingControl.Start(call: call, event: event)])
        }

        @Test func everyMeetingAsksAgain() async {
            let first = consent(MeetingStartRequest(call: call))
            first.hasToldParticipants = true
            _ = await first.start()
            #expect(!consent(MeetingStartRequest(call: call)).canStart)
        }

        @Test func resumingTheSameMeetingNeedsNoNewConsent() async throws {
            let meeting = Sample.meeting("Review", length: nil)
            let control = RecordingControl(current: Sample.live(MeetingRecord(meeting: meeting), .failed(message: "")), startedID: meeting.id)
            #expect(try await MeetingStarter(control: control).resume(meeting.id) == .resumed)
            #expect(control.starts.withLock { $0.count } == 1)
        }

        @Test func resumingAfterTheEndAsksAgain() async throws {
            let ended = Sample.meeting("Review"), open = Sample.meeting("Review", length: nil)
            let cases: [(LiveMeeting?, UUID)] = [
                (nil, open.id), (Sample.live(MeetingRecord(meeting: ended), .failed(message: "")), ended.id),
                (Sample.live(MeetingRecord(meeting: open)), open.id), (Sample.live(MeetingRecord(meeting: open), .failed(message: "")), UUID()),
            ]
            for (current, id) in cases {
                let control = RecordingControl(current: current)
                #expect(try await MeetingStarter(control: control).resume(id) == .needsConsent)
                #expect(control.starts.withLock { $0 }.isEmpty)
            }
        }

        @Test func aNewMeetingStartedByMistakeStopsAtOnce() async throws {
            let meeting = Sample.meeting("Review", length: nil)
            let control = RecordingControl(current: Sample.live(MeetingRecord(meeting: meeting), .failed(message: "")), startedID: UUID())
            #expect(try await MeetingStarter(control: control).resume(meeting.id) == .needsConsent)
            #expect(control.stops.withLock { $0 } == 1)
        }

        @Test func theExplanationFollowsTheSettings() {
            var settings = AppSettings()
            settings.ai.models[.assistant] = ModelRef(backend: .anthropicAPI, model: "a")
            settings.ai.models[.quick] = ModelRef(backend: .appleOnDevice, model: "b")
            settings.meetings.capturesSharedScreen = false
            let request = MeetingStartRequest(call: call)
            inLanguage(.english) {
                let mixed = MeetingDisclosure(settings: settings, request: request)
                #expect(mixed.destination == .providers([BackendID.anthropicAPI.displayName]))
                #expect(mixed.listens.contains("Zoom"))
                #expect(mixed.leaves.contains("only the ones you save"))
                #expect(mixed.leaves.contains("your connections"))
                #expect(mixed.stays.contains("discarded"))

                settings.meetings.keepsAudio = true
                settings.meetings.capturesSharedScreen = true
                let recording = MeetingDisclosure(settings: settings, request: MeetingStartRequest())
                #expect(recording.stays.contains("audio is kept"))
                #expect(recording.listens.contains("shared screen"))
                #expect(!recording.leaves.contains("only the ones you save"))

                settings.ai.models = [.assistant: ModelRef(backend: .appleOnDevice, model: "b")]
                let local = MeetingDisclosure(settings: settings, request: request)
                #expect(local.destination == .thisMac)
                #expect(!local.leaves.contains("your connections"))
                #expect(local.notice(in: .english).contains("nothing leaves my computer"))
                #expect(local.notice(in: .portuguese).contains("nada sai do meu computador"))
            }
        }

        @Test func anUnknownProviderIsNotHidden() {
            let disclosure = MeetingDisclosure(settings: AppSettings(), request: MeetingStartRequest())
            #expect(disclosure.destination == .providers([]))
            #expect(inLanguage(.english) { disclosure.leaves }.contains("the AI provider chosen in Settings"))
        }
    }

    @MainActor
    @Suite struct PeekTests {
        private let call = DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom", title: "Review")

        private func mention(_ answer: String?, id: UUID = UUID(), in meetingID: UUID = UUID()) -> MeetingMention {
            MeetingMention(meetingID: meetingID, question: "What was the rate?", insight: MeetingInsight(id: id, kind: .mention, text: "What was the rate?", detail: answer, time: 60))
        }

        @Test func aDetectedCallOffersToAssist() {
            let peek = inLanguage(.english) { MeetingPeeks.detected(call) }
            #expect(peek.title == "Zoom meeting" && peek.message == "Review")
            #expect(peek.actions.map(\.id) == ["meeting.assist", "meeting.ignore"])
            #expect(peek.actions.map(\.isPrimary) == [true, false])
        }

        @Test func anAnswerCanBeCopied() {
            let waiting = MeetingPeeks.called(mention(nil)), answered = MeetingPeeks.called(mention("0.8%"))
            #expect(waiting.actions.map(\.id) == ["meeting.open"])
            #expect(answered.actions.map(\.id) == ["meeting.copyAnswer", "meeting.open"])
            #expect(answered.title == "What was the rate?" && answered.message == "0.8%")
        }

        @Test func thereIsNothingToCopyWithoutAnAnswer() {
            let notch = NotchModel()
            var mention = mention(nil)
            MeetingPeeks.announce(mention, in: notch)
            let waiting = notch.state.peeks.map(\.message)
            mention.isUnanswered = true
            MeetingPeeks.announce(mention, in: notch)
            #expect(notch.state.peeks.count == 1 && notch.state.peeks.map(\.message) != waiting)
            #expect(notch.state.peeks.first?.actions.map(\.id) == ["meeting.open"])
        }

        @Test func theAnswerReplacesTheWaitingNotice() {
            let notch = NotchModel(), id = UUID()
            MeetingPeeks.announce(mention(nil, id: id), in: notch)
            #expect(notch.state.peeks.count == 1)
            MeetingPeeks.announce(mention("0.8%", id: id), in: notch)
            #expect(notch.state.peeks.map(\.message) == ["0.8%"])
        }

        @Test func noNoticeOverTheMeetingItself() {
            let notch = NotchModel(), meetingID = UUID()
            notch.send(.open(.meetings(meeting: meetingID)))
            MeetingPeeks.announce(mention("0.8%", in: meetingID), in: notch)
            #expect(notch.state.peeks.isEmpty)
        }

        @Test func theNoticeLeavesWithTheCall() {
            let notch = NotchModel()
            MeetingPeeks.announce(call, in: notch)
            #expect(notch.state.peeks.count == 1)
            MeetingPeeks.announce(nil as DetectedMeeting?, in: notch)
            #expect(notch.state.peeks.isEmpty)
        }

        @Test func assistingFromTheNoticeStillAsksForConsent() {
            let control = RecordingControl(), notch = NotchModel()
            var services = AppServices.demo()
            services.meetingControl = control
            let peek = MeetingPeeks.detected(call)
            #expect(MeetingPeeks.perform(peek.actions[0], on: peek, call: call, services: services, notch: notch))
            #expect(notch.state.route == .meetings(meeting: nil))
            #expect(MeetingsDesk.shared.takeRequest() == MeetingStartRequest(call: call))
            #expect(control.starts.withLock { $0 }.isEmpty)
            #expect(!MeetingPeeks.perform(Peek.Action(id: "other", title: ""), on: peek, call: nil, services: services, notch: notch))
        }
    }
}
