import Foundation
@testable import MeetingsFeature
import NocthlyCore
import NocthlyDemo
import Testing

private let aurora = Project(name: "Aurora"), casa = Project(name: "Casa"), over = Project(name: "Obra", isArchived: true)

/// Projects that open but cannot move anything.
private struct LockedProjects: ProjectsRepository {
    struct Refused: Error {}
    func projects() -> [Project] { [aurora, casa] }
    func project(id: UUID) -> Project? { projects().first { $0.id == id } }
    func save(_ project: Project) {}
    func delete(id: UUID) {}
    func items(in projectID: UUID, limit: Int) -> [ProjectItem] { [] }
    func assign(_ item: ProjectItemID, to projectID: UUID?) throws { throw Refused() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

extension MeetingsFeatureSuite {
    @MainActor
    @Suite struct MeetingProjectTests {
        private let notch = NotchModel()
        private let control = RecordingControl()
        private let screens = MeetingsDesk()
        private let call = DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom", title: "Review")

        init() { notch.send(.open(.meetings(meeting: nil))) }

        private func record(_ title: String, ago: TimeInterval, in project: Project?, saying text: String = "") -> MeetingRecord {
            var meeting = Sample.meeting(title, ago: ago)
            meeting.projectID = project?.id
            return MeetingRecord(meeting: meeting, segments: text.isEmpty ? [] : [Sample.line(text, at: 1)])
        }

        private func services(_ records: [MeetingRecord] = [], events: [CalendarEvent] = [], projects: [Project] = [aurora, casa]) async -> AppServices {
            var services = AppServices.demo(isEmpty: true)
            let meetings = DemoMeetings(records)
            services.meetings = meetings
            services.meetingControl = control
            services.calendar = DemoCalendar(events)
            services.projects = DemoProjects(projects, meetings: meetings)
            services.projectDesk = ProjectDesk(services.projects)
            await services.projectDesk.reload()
            return services
        }

        private func model(_ services: AppServices) -> MeetingsModel {
            let model = MeetingsModel(
                services: services, notch: notch, settings: SettingsStore(fileURL: nil), clock: Sample.clock, desk: screens
            ) { "" }
            model.receive(nil)
            return model
        }

        private func titles(_ list: MeetingListModel) -> [String] { list.groups.flatMap(\.meetings).map(\.title) }

        // MARK: The list

        @Test func theListAndTheSearchAreOfTheProjectInUse() async throws {
            let services = await services([
                record("One", ago: 3600, in: aurora, saying: "the beta is ready"), record("Two", ago: 7200, in: casa, saying: "the beta can wait"),
                record("Three", ago: 9000, in: nil),
            ])
            let model = model(services), list = model.list
            await list.loadMeetings()
            #expect(titles(list) == ["One", "Two", "Three"])
            #expect(list.groups.flatMap(\.meetings).map { model.project(of: $0)?.name } == ["Aurora", "Casa", nil])
            list.query = "beta"
            await list.search()
            #expect(Set(try #require(list.results).map(\.meeting.title)) == ["One", "Two"])

            services.projectDesk.use(casa.id)
            await list.followProject()
            #expect(titles(list) == ["Two"])
            #expect(list.results?.map(\.meeting.title) == ["Two"])
            // Its name is already in the header.
            #expect(list.groups.flatMap(\.meetings).allSatisfy { model.project(of: $0) == nil })
        }

        @Test func eventsOfOtherProjectsLeaveTheDay() async {
            control.places.withLock { $0 = ["Design": aurora.id, "Pricing": casa.id] }
            let services = await services(events: [Sample.event("Design", in: 20), Sample.event("Pricing", in: 60), Sample.event("Lunch", in: 90)])
            let list = model(services).list
            await list.loadAgenda()
            #expect(list.events.map(\.title) == ["Design", "Pricing", "Lunch"])
            services.projectDesk.use(casa.id)
            await list.followProject()
            // Nobody knows whose the lunch is.
            #expect(list.events.map(\.title) == ["Pricing", "Lunch"])
        }

        // MARK: A new one

        @Test func aMeetingGoesWithTheOnesBeforeIt() async {
            let services = await services()
            services.projectDesk.use(casa.id)
            func place(_ title: String) async -> UUID? {
                let request = MeetingStartRequest(call: DetectedMeeting(bundleID: "b", appName: "Zoom", title: title))
                return await MeetingPlace.project(for: request, services: services)?.id
            }
            control.places.withLock { $0 = ["Weekly": aurora.id, "Old": over.id] }
            #expect(await place("Weekly") == aurora.id)
            #expect(await place("Something new") == casa.id)
            // What is archived takes nothing new.
            #expect(await place("Old") == casa.id)
            services.projectDesk.use(nil)
            #expect(await place("Something new") == nil)
        }

        @Test func theConfirmationStartsItWhereTheScreenSays() async {
            control.places.withLock { $0 = ["Review": aurora.id] }
            let model = model(await services())
            model.projects.use(casa.id)
            model.ask(MeetingStartRequest(call: call))
            // Even when it is pressed before the place was found.
            await model.confirmConsent()
            #expect(control.starts.withLock { $0.map(\.project) } == [aurora.id])
        }

        @Test func aPlaceChosenInTheConsentSurvivesClosingThePanel() async {
            control.places.withLock { $0 = ["Review": aurora.id] }
            let services = await services(), request = MeetingStartRequest(call: call)
            let first = model(services)
            first.ask(request)
            guard case .consent(let consent) = first.screen else {
                Issue.record("There is no question")
                return
            }
            await consent.findPlace()
            #expect(consent.place?.project == aurora.id)
            consent.choose(nil)
            first.leave()

            let second = model(services)
            guard case .consent(let back) = second.screen else {
                Issue.record("The question is gone")
                return
            }
            await back.findPlace()
            #expect(back.place == ConsentModel.Place(project: nil))
            await second.confirmConsent()
            #expect(control.starts.withLock { $0.map(\.project) } == [nil])
        }

        @Test func theNoticeSaysWhereItWillGo() async {
            let services = await services()
            services.projectDesk.use(casa.id)
            await MeetingPeeks.announce(call, settings: AppSettings.Meetings(), services: services, in: notch)
            #expect(notch.state.peeks.first?.message == "Review · Casa")
            #expect(inLanguage(.english) { MeetingPeeks.detected(CallDetails(call: DetectedMeeting(bundleID: "b", appName: "Zoom")), in: aurora).message } == "Should Nocthly assist in Aurora?")
            await MeetingPeeks.announce(nil, settings: AppSettings.Meetings(), services: services, in: notch)
            #expect(notch.state.peeks.isEmpty)
        }

        // MARK: Moving

        @Test func movingTheRunningMeetingTellsTheService() async {
            var record = MeetingRecord(meeting: Sample.meeting("Review", length: nil))
            record.meeting.projectID = aurora.id
            let model = model(await services())
            model.receive(Sample.live(record))
            await model.live?.move(to: aurora.id)
            await model.live?.move(to: casa.id)
            #expect(model.live?.meeting.projectID == casa.id)
            #expect(control.moves.withLock { $0 } == [casa.id])
        }

        @Test func movingAPastMeetingCanBeUndone() async throws {
            let one = record("One", ago: 3600, in: aurora), services = await services([one]), model = model(services)
            func place() async throws -> UUID? { try await services.meetings.record(id: one.meeting.id)?.meeting.projectID }
            model.move(one.meeting, to: casa.id)
            await eventually { model.notice != nil }
            #expect(try await place() == casa.id)
            model.notice?.undo?()
            await eventually { (try? await place()) == aurora.id }
        }

        @Test func aMoveThatFailedSaysSo() async {
            var services = await services()
            services.projects = LockedProjects()
            let model = model(services)
            model.move(record("One", ago: 3600, in: aurora).meeting, to: casa.id)
            await eventually { model.notice != nil }
            // There is nothing to bring back.
            #expect(model.notice?.undo == nil)
        }

        @Test func aQuestionTakenToTheAssistantGoesWithItsMeeting() async {
            let one = record("One", ago: 3600, in: aurora), services = await services([one]), model = model(services)
            services.projectDesk.use(casa.id)
            model.continueInAssistant(AskModel.Exchange(id: UUID(), question: "What now?"), about: one.meeting)
            #expect(services.handoff.take()?.context.projectID == aurora.id)
        }
    }
}
