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

        private func consent(
            _ request: MeetingStartRequest, settings: AppSettings = AppSettings(), permissions: any PermissionsService = DemoPermissions()
        ) -> ConsentModel {
            var services = AppServices.demo()
            services.meetingControl = control
            services.permissions = permissions
            return ConsentModel(request: request, services: services, settings: settings)
        }

        @Test func nothingStartsUntilThePersonSaysItToldEverybody() async {
            let model = consent(MeetingStartRequest(call: call))
            await model.allow(.microphone)
            model.copyNotice()
            model.keepsImages = false
            #expect(control.starts.withLock { $0 }.isEmpty)
            #expect(await model.toldEveryone() != nil)
            #expect(control.starts.withLock { $0.count } == 1)
        }

        @Test func theConfirmationStartsWhatWasAsked() async {
            let event = Sample.event("Review", in: 0)
            #expect(await consent(MeetingStartRequest(call: call, event: event)).toldEveryone() != nil)
            #expect(control.starts.withLock { $0 } == [RecordingControl.Start(call: call, event: event)])
        }

        @Test func imagesAreChosenForThisMeetingOnly() async {
            let usual = consent(MeetingStartRequest(call: call))
            #expect(usual.keepsImages)
            _ = await usual.toldEveryone()
            #expect(control.snapshots.withLock { $0 }.isEmpty)

            let without = consent(MeetingStartRequest(call: call))
            without.keepsImages = false
            #expect(!without.notice.contains(inLanguage(.english) { "images" }) && !without.disclosure.notice(in: .english).contains("images"))
            _ = await without.toldEveryone()
            #expect(control.snapshots.withLock { $0 } == [false])
            #expect(consent(MeetingStartRequest(call: call)).keepsImages)
        }

        @Test func theMicrophoneIsAskedForBeforeListening() async {
            let permissions = AskedPermissions()
            _ = await consent(MeetingStartRequest(call: call), permissions: permissions).toldEveryone()
            #expect(permissions.requests.withLock { $0 } == [.microphone])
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
                #expect(mixed.destination == .providers([.init(id: "anthropicAPI", name: BackendID.anthropicAPI.displayName)]))
                #expect(mixed.sound.contains("Zoom"))
                #expect(mixed.text.contains("the images you save") && mixed.text.contains(BackendID.anthropicAPI.displayName))
                #expect(mixed.text.contains("your notes and connections"))
                // The summary reads all of it, so nobody is told that only a part goes.
                #expect(mixed.text.contains("The text and the images") && mixed.notice(in: .english).contains("reads the text of the meeting"))
                #expect(mixed.notice(in: .portuguese).contains("lê o texto da reunião"))
                #expect(inLanguage(.portuguese) { mixed.text }.contains("vão para a API do Claude,"))
                #expect(mixed.audio.contains("discarded"))
                #expect(!mixed.notice(in: .english).contains("images"))

                settings.meetings.keepsAudio = true
                settings.meetings.capturesSharedScreen = true
                let recording = MeetingDisclosure(settings: settings, request: MeetingStartRequest())
                #expect(recording.sound.contains("all the audio"))
                #expect(recording.audio.contains("is kept"))
                #expect(recording.text.contains("the images go to"))
                #expect(recording.notice(in: .english).contains("The audio is kept") && recording.notice(in: .english).contains("images of what is shared"))
                #expect(recording.notice(in: .portuguese).contains("imagens do que for compartilhado"))

                settings.ai.models = [.assistant: ModelRef(backend: .appleOnDevice, model: "b")]
                let local = MeetingDisclosure(settings: settings, request: request)
                #expect(local.destination == .thisMac)
                #expect(!local.text.contains("your connections"))
                #expect(local.notice(in: .english).contains("nothing leaves my computer") && !local.notice(in: .english).contains("AI"))
                #expect(local.notice(in: .portuguese).contains("nada sai do meu computador"))
            }
        }

        @Test func audioThatLeavesTheMacIsSaid() {
            var settings = AppSettings()
            settings.ai.models[.assistant] = ModelRef(backend: .appleOnDevice, model: "b")
            settings.meetings.engine = .deepgram
            let model = consent(MeetingStartRequest(call: call), settings: settings)
            inLanguage(.english) {
                #expect(model.disclosure.audio.contains("goes to Deepgram") && !model.disclosure.audio.contains("this Mac"))
                #expect(!model.disclosure.text.contains("never leaves"))
                let notice = model.disclosure.notice(in: .english), aviso = model.disclosure.notice(in: .portuguese)
                #expect(notice.contains("goes to Deepgram") && !notice.contains("nothing leaves") && !notice.contains("on my Mac"))
                #expect(aviso.contains("vai para a Deepgram") && !aviso.contains("nada sai") && !aviso.contains("no meu Mac"))

                // Changed in the settings while the question is open.
                model.keepsImages = false
                settings.meetings.engine = .elevenLabs
                settings.meetings.keepsAudio = true
                model.follow(settings)
                #expect(model.disclosure.audio.contains("ElevenLabs, which may keep it") && model.disclosure.audio.contains("on this Mac"))
                #expect(!model.keepsImages)
                settings.meetings.engine = .apple
                model.follow(settings)
                #expect(model.disclosure.audio.contains("becomes text on this Mac"))
            }
        }

        /// The tap hears the browser, whatever the service of the call is.
        @Test func aCallInABrowserSaysThatAllOfItIsHeard() {
            let meet = DetectedMeeting(bundleID: "com.google.Chrome", appName: "Google Meet", title: "Review")
            let model = consent(MeetingStartRequest(call: meet))
            #expect(model.service == "google-meet")
            #expect(inLanguage(.english) { model.disclosure.sound } == "all the browser audio")
        }

        @Test func anUnknownProviderIsNotHidden() {
            let disclosure = MeetingDisclosure(settings: AppSettings(), request: MeetingStartRequest())
            #expect(disclosure.destination == .providers([]))
            #expect(inLanguage(.english) { disclosure.text }.contains("the AI chosen in Settings"))
        }
    }

    @MainActor
    @Suite struct PeekTests {
        private let call = DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom", title: "Review")

        private func mention(_ answer: String?, id: UUID = UUID(), in meetingID: UUID = UUID()) -> MeetingMention {
            MeetingMention(meetingID: meetingID, question: "What was the rate?", insight: MeetingInsight(id: id, kind: .mention, text: "What was the rate?", detail: answer, time: 60))
        }

        @Test func aDetectedCallOffersToAssist() {
            let peek = inLanguage(.english) { MeetingPeeks.detected(CallDetails(call: call)) }
            #expect(peek.title == "Zoom meeting" && peek.message == "Review" && peek.service == "zoom")
            #expect(peek.actions.map(\.id) == ["meeting.assist", "meeting.ignore", "meeting.mute"])
            #expect(peek.actions.map(\.isPrimary) == [true, false, false])
            // Only the last one has no words.
            #expect(peek.actions.map { $0.symbol == nil } == [true, true, false])
        }

        /// Without a mark of the service, the icon of the app is what tells it.
        @Test func anAppWithoutAMarkShowsItsIcon() {
            let peek = MeetingPeeks.detected(CallDetails(call: DetectedMeeting(bundleID: "com.apple.FaceTime", appName: "FaceTime")))
            #expect(peek.service == nil && peek.app == "com.apple.FaceTime")
        }

        @Test func aCallInABrowserShowsTheServiceOfItsEvent() {
            let event = CalendarEvent(id: "1", title: "Review", start: Sample.now, end: Sample.now, joinURL: URL(string: "https://meet.google.com/a"))
            let page = DetectedMeeting(bundleID: "com.apple.Safari", appName: "Safari")
            let peek = inLanguage(.english) { MeetingPeeks.detected(CallDetails(call: page.named(by: event), event: event)) }
            #expect(peek.title == "Google Meet meeting" && peek.service == "google-meet" && peek.message == "Review")
            #expect(MeetingPeeks.detected(CallDetails(call: page)).service == nil)
        }

        @Test func anAnswerCanBeCopied() {
            let waiting = MeetingPeeks.called(mention(nil)), answered = MeetingPeeks.called(mention("0.8%"))
            #expect(waiting.actions.map(\.id) == ["meeting.open"])
            #expect(answered.actions.map(\.id) == ["meeting.copyAnswer", "meeting.open"])
            #expect(answered.title == "What was the rate?" && answered.message == "0.8%")
        }

        /// The notice is plain text, and what is copied from it goes to a chat.
        @Test func theNoticeSaysTheAnswerWithoutItsMarks() {
            #expect(MeetingPeeks.called(mention("It was **0.8%** [23:58], see [the notes](https://example.com).")).message == "It was 0.8%, see the notes.")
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

        private func services(_ control: RecordingControl) -> AppServices {
            var services = AppServices.demo()
            services.meetingControl = control
            return services
        }

        @Test func theNoticeLeavesWithTheCall() async {
            let notch = NotchModel(), services = services(RecordingControl())
            await MeetingPeeks.announce(call, settings: AppSettings.Meetings(), services: services, in: notch)
            #expect(notch.state.peeks.count == 1)
            await MeetingPeeks.announce(nil, settings: AppSettings.Meetings(), services: services, in: notch)
            #expect(notch.state.peeks.isEmpty)
        }

        @Test func assistingFromTheNoticeStillAsksForConsent() {
            let control = RecordingControl(), notch = NotchModel(), services = services(control), settings = SettingsStore(fileURL: nil)
            let peek = MeetingPeeks.detected(CallDetails(call: call)), request = MeetingStartRequest(call: call)
            #expect(MeetingPeeks.perform(peek.actions[0], on: peek, request: request, settings: settings, services: services, notch: notch))
            #expect(notch.state.route == .meetings(meeting: nil))
            #expect(MeetingsDesk.shared.takeRequest() == request)
            #expect(control.starts.withLock { $0 }.isEmpty)
            let other = Peek.Action(id: "other", title: "")
            #expect(!MeetingPeeks.perform(other, on: peek, request: nil, settings: settings, services: services, notch: notch))
        }

        /// How many notices a call has when it arrives and when it comes back.
        @Test(arguments: [(false, [1, 0]), (true, [1, 1])])
        func aCallThatComesBackIsToldAgainOnlyWhenAsked(repeats: Bool, notices: [Int]) async {
            let control = RecordingControl(), notch = NotchModel(), services = services(control)
            var settings = AppSettings.Meetings()
            settings.repeatsNotices = repeats
            var seen: [Int] = []
            for isReturning in [false, true] {
                control.known.withLock { [call] in $0 = CallDetails(call: call, isReturning: isReturning) }
                await MeetingPeeks.announce(call, settings: settings, services: services, in: notch)
                seen.append(notch.state.peeks.count)
                await MeetingPeeks.announce(nil, settings: settings, services: services, in: notch)
            }
            #expect(seen == notices)
        }

        /// One call ends as another comes back: the notice on the screen would be about the wrong one.
        @Test func aCallThatComesBackTakesTheNoticeOfTheOther() async {
            let control = RecordingControl(), notch = NotchModel(), services = services(control)
            let teams = DetectedMeeting(bundleID: "com.microsoft.teams2", appName: "Microsoft Teams")
            await MeetingPeeks.announce(teams, settings: AppSettings.Meetings(), services: services, in: notch)
            #expect(notch.state.peeks.count == 1)
            control.known.withLock { [call] in $0 = CallDetails(call: call, isReturning: true) }
            await MeetingPeeks.announce(call, settings: AppSettings.Meetings(), services: services, in: notch)
            #expect(notch.state.peeks.isEmpty)
        }

        @Test func neverMeansNever() async {
            let notch = NotchModel()
            var settings = AppSettings.Meetings()
            settings.detectsMeetings = false
            settings.repeatsNotices = true
            #expect(await MeetingPeeks.announce(call, settings: settings, services: services(RecordingControl()), in: notch) == nil)
            #expect(notch.state.peeks.isEmpty)
        }

        @Test func anAppCanBeMutedFromItsNoticeAndBack() async throws {
            let notch = NotchModel(), services = services(RecordingControl()), settings = SettingsStore(fileURL: nil)
            func tell() async { await MeetingPeeks.announce(call, settings: settings.settings.meetings, services: services, in: notch) }
            func press(_ action: String) throws {
                let peek = try #require(notch.state.peeks.last)
                let button = try #require(peek.actions.first { $0.id == action })
                MeetingPeeks.perform(button, on: peek, request: nil, settings: settings, services: services, notch: notch)
                notch.send(.dismissPeek(id: peek.id))
            }
            await tell()
            try press("meeting.mute")
            #expect(settings.settings.meetings.mutedApps == [call.bundleID])
            // It says what it did, with the way back.
            #expect(notch.state.peeks.map(\.route) == [.settings(.meetings)])
            await tell()
            #expect(notch.state.peeks.count == 1)
            try press("meeting.unmute")
            #expect(settings.settings.meetings.mutedApps.isEmpty)
            await tell()
            #expect(notch.state.peeks.count == 1)
        }
    }
}
