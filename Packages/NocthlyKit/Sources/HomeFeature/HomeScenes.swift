import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import SwiftUI

public enum HomeScenes {
    public static func all() -> [SnapshotScene] {
        [
            // At rest, with the keyboard in another app: no caret, and the keys that bring it.
            scene("home-next-event", HomeSamples.services(events: [HomeSamples.nextCall], captures: HomeSamples.captures)),
            // The same meeting last week was transcribed.
            scene("home-event-series", HomeSamples.services(events: [HomeSamples.nextCall], met: HomeSamples.lastWeek)),
            scene("home-later-event", HomeSamples.services(events: [HomeSamples.laterCall])),
            // Somebody asks whether the person goes: three notches to answer, the one that was given, and one that did not get there.
            scene("home-invitation", HomeSamples.services(events: [HomeSamples.invitation(.pending)])),
            scene("home-invitation-answered", HomeSamples.services(events: [HomeSamples.invitation(.tentative)])),
            scene("home-invitation-failed", HomeSamples.refusing(HomeSamples.invitation(.pending))),
            scene("home-invitation-mac", HomeSamples.services(events: [HomeSamples.macInvitation])),
            scene("home-free", HomeSamples.services(events: [])),
            scene("home-meeting", HomeSamples.services(live: DemoData.live)),
            scene("home-recording", HomeSamples.services(recordingSince: DemoData.now.addingTimeInterval(-74))),
            scene("home-approval", HomeSamples.services(), activities: [HomeSamples.working], approval: DemoData.approval),
            scene("home-working", HomeSamples.services(), activities: [HomeSamples.working]),
            // Something plays: one more line.
            scene("home-playing", HomeSamples.services(events: [HomeSamples.nextCall], playing: HomeSamples.song), height: 36 + 6 + 150 + 44 + 20),
            // The line at work.
            scene("home-ready", HomeSamples.services(events: [HomeSamples.nextCall]), hasKeyboard: true),
            scene("home-typing", HomeSamples.services(), question: L("lança", "launch"), height: 36 + 6 + 40 + 8 + 5 * 36 + 9 + 20),
            scene("home-long-question", HomeSamples.services(), question: HomeSamples.longQuestion, height: 36 + 6 + 120 + 8 + 2 * 36 + 9 + 20),
            // Speaking instead: while it is heard, the first time in a language, and without the microphone.
            scene("home-dictating", HomeSamples.services(), speaks: true, height: 36 + 6 + 80 + 8 + 2 * 36 + 9 + 20),
            scene(
                "home-dictation-language", HomeSamples.speaking(DemoDictation([.preparing(progress: 0.42)])), speaks: true,
                height: 36 + 6 + 40 + 40 + 14 + 96 + 20
            ),
            scene(
                "home-dictation-problem", HomeSamples.speaking(DemoDictation(error: .noMicrophone)), speaks: true, height: 36 + 6 + 40 + 40 + 14 + 96 + 20
            ),
            // With projects: everything together, one of them in use, and one with nothing in it.
            scene("home-projects", HomeSamples.services(events: [HomeSamples.nextCall]), projects: .everything),
            scene("home-project", HomeSamples.services(events: DemoData.events), projects: .one(DemoData.launchProjectID)),
            scene("home-project-free", HomeSamples.newProject(), projects: .one(HomeSamples.newProjectID)),
            scene("home-project-typing", HomeSamples.services(), question: L("lança", "launch"), projects: .everything, height: 36 + 6 + 40 + 8 + 5 * 36 + 9 + 20),
            scene("home-switcher", HomeSamples.services(events: [HomeSamples.nextCall]), projects: .open, height: 36 + 24 + 10 + 4 * 32 + 11 + 24),
            // Without an AI it still finds and takes notes.
            scene("home-first-run", HomeSamples.firstRun(), hasModel: false),
            scene("home-error", HomeSamples.broken()),
        ]
    }

    /// How much of the projects a picture shows.
    private enum Projects: Equatable { case none, everything, one(UUID), open }

    private static func scene(
        _ name: String, _ services: AppServices, activities: [LiveActivity] = [], approval: ApprovalRequest? = nil, question: String = "",
        speaks: Bool = false, hasModel: Bool = true, hasKeyboard: Bool = false, projects: Projects = .none, height: CGFloat? = nil
    ) -> SnapshotScene {
        let notch = NotchModel()
        notch.send(.open(.home))
        notch.send(.activities(activities))
        if let approval {
            let approvals = services.approvals
            Task { _ = await approvals.decide(approval) }
        }
        let settings = SettingsStore(fileURL: nil)
        if hasModel { settings.settings.ai.models[.assistant] = DemoModels.standard }
        let model = HomeModel(services: services, notch: notch, settings: settings, fixedNow: DemoData.now)
        model.question = question
        let size = NotchLayout.size(for: .home), desk = services.projectDesk
        if case .one(let id) = projects { desk.use(id) }
        return SnapshotScene(name, size: CGSize(width: size.width, height: height ?? size.height)) {
            HomeRootView(model: model, askShortcut: "⌃⌥P")
                .environment(\.nHasKeyboard, hasKeyboard || !question.isEmpty)
                .environment(\.nShowsProjects, projects == .open)
                .nocthlyEnvironment()
                .task { if projects != .none { await desk.reload() } }
                // Not before there is a field: the scenes are made long before they are drawn.
                .onAppear { if speaks { model.dictation.start() } }
        }
    }
}

/// Situations the shared demo data does not cover.
private enum HomeSamples {
    static func services(
        live: LiveMeeting? = nil, events: [CalendarEvent] = DemoData.events, captures: [CaptureItem] = [], recordingSince: Date? = nil,
        playing: NowPlaying? = nil, met: Meeting? = nil
    ) -> AppServices {
        var services = AppServices.demo()
        if let met { services.meetings = DemoMeetings([MeetingRecord(meeting: met)]) }
        services.media = DemoMedia(playing)
        services.meetingControl = DemoMeetingControl(live: live)
        services.calendar = DemoCalendar(events)
        services.capture = SampleCapture(state: recordingSince.map { .recording(startedAt: $0) } ?? .idle)
        let store = DemoCaptures()
        captures.forEach(store.save)
        services.captures = store
        return services
    }

    static func speaking(_ dictation: DemoDictation) -> AppServices {
        var services = services()
        services.dictation = dictation
        return services
    }

    static var lastWeek: Meeting {
        var event = nextCall
        event.start -= 604_800
        event.end -= 604_800
        var known = LinkedEvent(event)
        known.id = "\(event.id)@1"
        return Meeting(title: event.title, appName: "Google Meet", startedAt: event.start, endedAt: event.end, attendees: event.attendees, event: known)
    }

    static let newProjectID = UUID()

    static func newProject() -> AppServices {
        var services = services(events: [])
        services.projects = DemoProjects(DemoData.projects + [
            Project(id: newProjectID, name: L("Reforma", "Renovation"), symbol: "🏡", colorHex: Project.colors[3]),
        ])
        services.projectDesk = ProjectDesk(services.projects)
        return services
    }

    static func firstRun() -> AppServices {
        var services = AppServices.demo(isEmpty: true)
        services.backends = services.backends.map { DemoBackend(id: $0.id, state: .needsKey) }
        services.permissions = SamplePermissions()
        return services
    }

    static var song: NowPlaying {
        var song = DemoData.song
        song.artwork = SampleCovers.night
        return song
    }

    static func broken() -> AppServices {
        var services = AppServices.demo()
        services.media = DemoMedia()
        services.meetingControl = DemoMeetingControl(live: nil)
        services.calendar = BrokenCalendar()
        services.notes = BrokenNotes()
        services.conversations = BrokenConversations()
        services.meetings = BrokenMeetings()
        services.captures = BrokenCaptures()
        return services
    }

    static var working: LiveActivity {
        .agentWorking(conversation: DemoData.conversationID, label: L("Buscando no Notion", "Searching Notion"))
    }

    static var nextCall: CalendarEvent {
        CalendarEvent(
            id: "next", title: L("Revisão de preços com a Northwind", "Pricing review with Northwind"),
            start: DemoData.now.addingTimeInterval(240), end: DemoData.now.addingTimeInterval(2940),
            calendarName: L("Trabalho", "Work"), colorHex: "#34D399", attendees: ["Marina Alves", "Theo Brandt", "Priya Nair"],
            joinURL: URL(string: "https://meet.google.com/abc-defg-hij")
        )
    }

    static func invitation(_ reply: EventReply) -> CalendarEvent {
        var event = nextCall
        event.start += 1200
        event.end += 1200
        event.reply = reply
        return event
    }

    /// Only the calendar of the Mac can answer it.
    static var macInvitation: CalendarEvent {
        var event = laterCall
        event.awaitsReply = true
        event.url = URL(filePath: "/System/Applications/Calendar.app")
        return event
    }

    static func refusing(_ event: CalendarEvent) -> AppServices {
        var services = services(events: [event])
        let desk = CalendarDesk(BrokenCalendar(), permissions: services.permissions)
        desk.answer(.accepted, to: event)
        services.calendarDesk = desk
        return services
    }

    static var laterCall: CalendarEvent {
        CalendarEvent(
            id: "later", title: L("Weekly de design", "Design weekly"),
            start: DemoData.now.addingTimeInterval(4680), end: DemoData.now.addingTimeInterval(8280),
            calendarName: L("Trabalho", "Work"), colorHex: "#8B7CFF", attendees: ["Marina Alves", "Theo Brandt", "Caio Prado", "Lia Sato", "Priya Nair"],
            joinURL: URL(string: "https://us02web.zoom.us/j/123456789")
        )
    }

    static var captures: [CaptureItem] {
        [
            CaptureItem(
                kind: .screenshot, fileURL: URL(fileURLWithPath: "/nonexistent/sample.png"), createdAt: DemoData.now.addingTimeInterval(-900),
                pixelWidth: 1600, pixelHeight: 900, recognizedText: L("Taxa de erro por semana", "Error rate by week")
            ),
            CaptureItem(
                kind: .recording, fileURL: URL(fileURLWithPath: "/nonexistent/sample.mov"), createdAt: DemoData.now.addingTimeInterval(-7400),
                pixelWidth: 1600, pixelHeight: 900, duration: 32
            ),
        ]
    }

    static var longQuestion: String {
        L(
            "Compare o plano de lançamento do Notion com o que combinamos na reunião de ontem e me diga o que mudou, quem ficou responsável por cada item e o que ainda não tem dono",
            "Compare the launch plan in Notion with what we agreed in yesterday's meeting and tell me what changed, who owns each item and what still has no owner"
        )
    }
}

private struct SampleCapture: CaptureService {
    let state: RecordingState
    func windows() -> [CapturableWindow] { [] }
    func screenshot(_ target: CaptureTarget, showsCursor: Bool) -> Data { Data() }
    func startRecording(_ target: CaptureTarget, settings: AppSettings.Capture) {}
    func stopRecording() -> CaptureItem { DemoCapture().stopRecording() }
    func recordingState() -> AsyncStream<RecordingState> { AsyncStream { $0.yield(state) } }
    func recognizeText(in imageData: Data) -> String { "" }
}

private struct SamplePermissions: PermissionsService {
    func status(of kind: PermissionKind) -> PermissionStatus { .notDetermined }
    func request(_ kind: PermissionKind) -> PermissionStatus { .granted }
    func openSettings(for kind: PermissionKind) {}
}

private struct Broken: Error {}

private struct BrokenCalendar: CalendarService {
    func events(from start: Date, to end: Date) throws -> [CalendarEvent] { throw Broken() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
    func addReminder(title: String, notes: String?, due: Date?) throws { throw Broken() }
    func reply(_ reply: EventReply, to event: CalendarEvent) throws { throw CalendarFailure.tooSlow }
}

private struct BrokenNotes: NotesRepository {
    func notes(in projectID: UUID?) throws -> [Note] { throw Broken() }
    func note(id: UUID) throws -> Note? { throw Broken() }
    func save(_ note: Note) throws { throw Broken() }
    func delete(id: UUID) throws { throw Broken() }
    func search(_ query: String, in projectID: UUID?, limit: Int) throws -> [NoteSearchHit] { throw Broken() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

private struct BrokenConversations: ConversationsRepository {
    func conversations(in projectID: UUID?, limit: Int) throws -> [Conversation] { throw Broken() }
    func conversation(id: UUID) throws -> Conversation? { throw Broken() }
    func save(_ conversation: Conversation) throws { throw Broken() }
    func delete(id: UUID) throws { throw Broken() }
    func messages(in conversationID: UUID) throws -> [ChatMessage] { throw Broken() }
    func save(_ message: ChatMessage, in conversationID: UUID) throws { throw Broken() }
    func rewind(_ conversationID: UUID, before messageID: UUID) throws { throw Broken() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

private struct BrokenMeetings: MeetingsRepository {
    func meetings(in projectID: UUID?, limit: Int) throws -> [Meeting] { throw Broken() }
    func record(id: UUID) throws -> MeetingRecord? { throw Broken() }
    func save(_ meeting: Meeting) throws { throw Broken() }
    func append(_ segments: [TranscriptSegment], to meetingID: UUID) throws { throw Broken() }
    func save(_ insight: MeetingInsight, in meetingID: UUID) throws { throw Broken() }
    func save(_ shot: MeetingShot, in meetingID: UUID) throws { throw Broken() }
    func deleteInsight(id: UUID, from meetingID: UUID) throws { throw Broken() }
    func delete(id: UUID) throws { throw Broken() }
    func deleteShot(id: UUID, from meetingID: UUID) throws { throw Broken() }
    func search(_ query: String, in projectID: UUID?, limit: Int) throws -> [(meeting: Meeting, segment: TranscriptSegment)] { throw Broken() }
    func folder(for meetingID: UUID) throws -> URL { throw Broken() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

private struct BrokenCaptures: CapturesRepository {
    func captures(limit: Int) throws -> [CaptureItem] { throw Broken() }
    func save(_ item: CaptureItem) throws { throw Broken() }
    func delete(id: UUID, deletingFile: Bool) throws { throw Broken() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}
