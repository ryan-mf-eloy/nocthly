import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import Testing
@testable import MeetingsFeature

extension MeetingsFeatureSuite {
    /// The language and the event of a meeting, chosen where the meeting is.
    @MainActor
    @Suite struct ChoicesTests {
        private let call = DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom", title: "Call")
        private let control = RecordingControl()
        private let review = Sample.event("Review", in: 0), budget = Sample.event("Budget", in: 0)

        private func consent(_ request: MeetingStartRequest, settings: AppSettings = AppSettings(), services: AppServices = .demo()) -> ConsentModel {
            var services = services
            services.meetingControl = control
            return ConsentModel(request: request, services: services, settings: settings)
        }

        // MARK: Event

        @Test func whatTheAppThinksIsShownAndStillOnlyAThought() async {
            control.suggested.withLock { $0 = review }
            let model = consent(MeetingStartRequest(call: call))
            #expect(model.link == nil && model.title == "Call")
            await model.findEvent()
            #expect(model.link?.event == review && model.title == "Review")
            _ = await model.toldEveryone()
            #expect(control.starts.withLock { $0.first?.event } == review && control.links.withLock { $0 }.isEmpty)
        }

        @Test func whatThePersonSaysIsNotLookedForAgain() async {
            control.suggested.withLock { $0 = review }
            for choice in [budget, nil] {
                let model = consent(MeetingStartRequest(call: call))
                await model.findEvent()
                await model.link(to: choice)
                await model.findEvent()
                #expect(model.link?.event == choice)
                _ = await model.toldEveryone()
            }
            #expect(control.starts.withLock { $0.map(\.event) } == [budget, nil] && control.links.withLock { $0 } == [budget, nil])
        }

        @Test func theProjectFollowsTheEventUntilThePersonChoosesOne() async {
            let (work, home) = (DemoData.launchProjectID, DemoData.clientProjectID)
            control.places.withLock { $0 = ["Review": work, "Budget": home] }
            let services = AppServices.demo()
            await services.projectDesk.reload()
            let model = consent(MeetingStartRequest(call: call, event: review), services: services)
            await model.link(to: budget)
            #expect(model.place?.project == home)
            model.choose(work)
            await model.link(to: review)
            await model.link(to: nil)
            #expect(model.place?.project == work)
        }

        // MARK: Language

        @Test func theLastLanguageIsTheOneOfTheNextMeeting() {
            var settings = AppSettings()
            settings.meetings.locale = "pt-BR"
            #expect(consent(MeetingStartRequest(call: call), settings: settings).language == "pt-BR")
            settings.meetings.lastLocale = "es-ES"
            #expect(consent(MeetingStartRequest(call: call), settings: settings).language == "es-ES")
            settings.meetings.engine = .multilingual
            #expect(consent(MeetingStartRequest(call: call), settings: settings).language == nil)
        }

        @Test func theNoticeIsInTheLanguageOfTheMeetingUntilAnotherIsChosen() {
            var settings = AppSettings()
            settings.meetings.lastLocale = "pt-BR"
            let model = consent(MeetingStartRequest(call: call), settings: settings)
            #expect(model.noticeLanguage == .portuguese)
            settings.meetings.lastLocale = "en-US"
            model.follow(settings)
            #expect(model.noticeLanguage == .english)
            model.noticeLanguage = .portuguese
            settings.meetings.lastLocale = "fr-FR"
            model.follow(settings)
            #expect(model.noticeLanguage == .portuguese)
        }

        @Test func choosingALanguageKeepsItAndChangesTheMeetingGoingOn() async {
            var services = AppServices.demo()
            services.meetingControl = control
            let settings = SettingsStore(fileURL: nil), notch = NotchModel()
            notch.send(.open(.meetings(meeting: nil)))
            let model = MeetingsModel(services: services, notch: notch, settings: settings, clock: Sample.clock, desk: MeetingsDesk(), opensRunningMeeting: false)
            model.receive(nil)
            model.speak("en-GB")
            #expect(settings.settings.meetings.lastLocale == "en-GB" && settings.settings.meetings.locale == nil)
            await Task.yield()
            #expect(control.languages.withLock { $0 }.isEmpty)
            model.receive(Sample.live(MeetingRecord(meeting: Sample.meeting("Review", length: nil))))
            model.speak("es-ES")
            await eventually { control.languages.withLock { $0 } == ["es-ES"] }
            await eventually { settings.settings.meetings.lastLocale == "es-ES" }
            control.unknownLanguages.withLock { $0 = ["tlh"] }
            model.speak("tlh")
            await eventually { control.languages.withLock { $0.count } == 2 }
            await Task.yield()
            #expect(settings.settings.meetings.lastLocale == "es-ES")
        }
    }
}
