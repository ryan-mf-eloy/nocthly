import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import SwiftUI

public enum HomeScenes {
    public static func all() -> [SnapshotScene] {
        [
            // A meeting being assisted, the next event beside it.
            scene("home-meeting", HomeSamples.services()),
            // Four minutes to the next call: joining is the obvious thing to do.
            scene("home-next-event", HomeSamples.services(live: nil, events: [HomeSamples.nextCall], captures: HomeSamples.captures)),
            scene("home-quiet", HomeSamples.services(live: nil, events: [])),
            scene("home-recording", HomeSamples.services(live: nil, recordingSince: DemoData.now.addingTimeInterval(-74))),
            scene("home-approval", HomeSamples.services(), activities: [HomeSamples.working], approval: DemoData.approval),
            scene("home-working", HomeSamples.services(live: nil), activities: [HomeSamples.working]),
            scene("home-long-question", HomeSamples.services(live: nil), question: HomeSamples.longQuestion),
            scene("home-first-run", HomeSamples.firstRun()),
            scene("home-error", HomeSamples.broken()),
        ]
    }

    private static func scene(
        _ name: String, _ services: AppServices, activities: [LiveActivity] = [], approval: ApprovalRequest? = nil, question: String = ""
    ) -> SnapshotScene {
        let notch = NotchModel()
        notch.send(.open(.home))
        notch.send(.activities(activities))
        if let approval {
            let approvals = services.approvals
            Task { _ = await approvals.decide(approval) }
        }
        let model = HomeModel(services: services, notch: notch, settings: SettingsStore(fileURL: nil), fixedNow: DemoData.now)
        model.question = question
        return SnapshotScene(name, size: NotchLayout.size(for: .home)) {
            HomeRootView(model: model)
                // The strip beside the camera, which the app shell keeps.
                .padding(.top, 32)
                .nocthlyEnvironment()
        }
    }
}

/// Situations the shared demo data does not cover.
private enum HomeSamples {
    static func services(
        live: LiveMeeting? = DemoData.live, events: [CalendarEvent] = DemoData.events, captures: [CaptureItem] = [],
        recordingSince: Date? = nil
    ) -> AppServices {
        var services = AppServices.demo()
        services.meetingControl = DemoMeetingControl(live: live)
        services.calendar = DemoCalendar(events)
        services.capture = SampleCapture(state: recordingSince.map { .recording(startedAt: $0) } ?? .idle)
        let store = DemoCaptures()
        captures.forEach(store.save)
        services.captures = store
        return services
    }

    static func firstRun() -> AppServices {
        var services = AppServices.demo(isEmpty: true)
        services.backends = services.backends.map { DemoBackend(id: $0.id, state: .needsKey) }
        services.permissions = SamplePermissions()
        return services
    }

    static func broken() -> AppServices {
        var services = AppServices.demo()
        services.meetingControl = DemoMeetingControl(live: nil)
        services.calendar = BrokenCalendar()
        services.notes = BrokenNotes()
        services.conversations = BrokenConversations()
        services.meetings = BrokenMeetings()
        services.captures = BrokenCaptures()
        return services
    }

    static var working: LiveActivity {
        .agentWorking(conversation: DemoData.conversationID, label: L("Buscar no Notion", "Search Notion"))
    }

    static var nextCall: CalendarEvent {
        CalendarEvent(
            id: "next", title: L("Revisão de preços com a Northwind", "Pricing review with Northwind"),
            start: DemoData.now.addingTimeInterval(240), end: DemoData.now.addingTimeInterval(2940),
            calendarName: L("Trabalho", "Work"), colorHex: "#34D399", attendees: ["Marina Alves", "Theo Brandt", "Priya Nair"],
            joinURL: URL(string: "https://meet.example.com/northwind")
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
}

private struct BrokenNotes: NotesRepository {
    func notes() throws -> [Note] { throw Broken() }
    func note(id: UUID) throws -> Note? { throw Broken() }
    func save(_ note: Note) throws { throw Broken() }
    func delete(id: UUID) throws { throw Broken() }
    func search(_ query: String, limit: Int) throws -> [NoteSearchHit] { throw Broken() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

private struct BrokenConversations: ConversationsRepository {
    func conversations(limit: Int) throws -> [Conversation] { throw Broken() }
    func conversation(id: UUID) throws -> Conversation? { throw Broken() }
    func save(_ conversation: Conversation) throws { throw Broken() }
    func delete(id: UUID) throws { throw Broken() }
    func messages(in conversationID: UUID) throws -> [ChatMessage] { throw Broken() }
    func save(_ message: ChatMessage, in conversationID: UUID) throws { throw Broken() }
    func rewind(_ conversationID: UUID, before messageID: UUID) throws { throw Broken() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

private struct BrokenMeetings: MeetingsRepository {
    func meetings(limit: Int) throws -> [Meeting] { throw Broken() }
    func record(id: UUID) throws -> MeetingRecord? { throw Broken() }
    func save(_ meeting: Meeting) throws { throw Broken() }
    func append(_ segments: [TranscriptSegment], to meetingID: UUID) throws { throw Broken() }
    func save(_ insight: MeetingInsight, in meetingID: UUID) throws { throw Broken() }
    func save(_ shot: MeetingShot, in meetingID: UUID) throws { throw Broken() }
    func delete(id: UUID) throws { throw Broken() }
    func deleteShot(id: UUID, from meetingID: UUID) throws { throw Broken() }
    func search(_ query: String, limit: Int) throws -> [(meeting: Meeting, segment: TranscriptSegment)] { throw Broken() }
    func folder(for meetingID: UUID) throws -> URL { throw Broken() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

private struct BrokenCaptures: CapturesRepository {
    func captures(limit: Int) throws -> [CaptureItem] { throw Broken() }
    func save(_ item: CaptureItem) throws { throw Broken() }
    func delete(id: UUID, deletingFile: Bool) throws { throw Broken() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}
