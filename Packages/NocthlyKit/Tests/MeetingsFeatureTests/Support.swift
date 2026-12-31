import Foundation
import NocthlyCore
import NocthlyDemo
import Testing
@testable import MeetingsFeature

/// The language is global, so everything that reads it runs one test at a time.
@Suite(.serialized) enum MeetingsFeatureSuite {}

func inLanguage<Result>(_ language: AppLanguage, _ body: () throws -> Result) rethrows -> Result {
    try AppLanguage.speaking(language, body)
}

enum Sample {
    /// Friday, 15 January 2027, 10:42 in São Paulo.
    static let clock = MeetingsClock.fixed(DemoData.now, timeZone: TimeZone(identifier: "America/Sao_Paulo"))
    static let now = DemoData.now

    static func meeting(_ title: String = "", app: String = "Zoom", ago: TimeInterval = 0, length: TimeInterval? = 1800, summary: String = "") -> Meeting {
        let start = now.addingTimeInterval(-ago)
        return Meeting(title: title, appName: app, startedAt: start, endedAt: length.map { start.addingTimeInterval($0) }, summary: summary)
    }

    static func event(_ title: String, in minutes: Double, lasting: Double = 30, isAllDay: Bool = false) -> CalendarEvent {
        let start = now.addingTimeInterval(minutes * 60)
        return CalendarEvent(id: title, title: title, start: start, end: start.addingTimeInterval(lasting * 60), isAllDay: isAllDay, calendarName: "Work", colorHex: "#7C7CFF")
    }

    static func line(_ text: String, at start: TimeInterval, by speaker: String? = "Marina", source: AudioSource = .others) -> TranscriptSegment {
        TranscriptSegment(source: source, speaker: source == .me ? nil : speaker, text: text, start: start, end: start + 5)
    }

    static func live(_ record: MeetingRecord, _ status: LiveMeeting.Status = .listening) -> LiveMeeting { LiveMeeting(record: record, status: status) }
}

/// Records what the screen asks of the meeting service.
final class RecordingControl: MeetingControlling {
    struct Start: Hashable {
        var call: DetectedMeeting?
        var event: CalendarEvent?
        var project: UUID?
    }

    let starts = MutexBox<[Start]>([])
    let stops = MutexBox(0)
    let snapshots = MutexBox<[Bool]>([])
    /// What happens on the Mac before the meeting begins.
    let whileStarting = MutexBox<(@Sendable () async -> Void)?>(nil)
    let moves = MutexBox<[UUID?]>([])
    /// Where the meetings before it went, by the title of an event or a call.
    let places = MutexBox<[String: UUID]>([:])
    /// What is known of a call, when it is more than the call.
    let known = MutexBox<CallDetails?>(nil)
    /// The event the app thinks the meeting is, and what the person said it is.
    let suggested = MutexBox<CalendarEvent?>(nil)
    let links = MutexBox<[CalendarEvent?]>([])
    let languages = MutexBox<[String]>([])
    let current: MutexBox<LiveMeeting?>
    private let startedID: UUID
    private let answers: @Sendable (String) -> AsyncThrowingStream<String, any Error>

    init(
        current: LiveMeeting? = nil, startedID: UUID = UUID(),
        answers: @escaping @Sendable (String) -> AsyncThrowingStream<String, any Error> = { _ in AsyncThrowingStream { $0.finish() } }
    ) {
        self.current = MutexBox(current)
        self.startedID = startedID
        self.answers = answers
    }

    func live() -> AsyncStream<LiveMeeting?> { AsyncStream { $0.yield(current.withLock { $0 }) } }
    func mentions() -> AsyncStream<MeetingMention> { AsyncStream { $0.finish() } }
    func detected() -> AsyncStream<DetectedMeeting?> { AsyncStream { $0.finish() } }
    func details(of call: DetectedMeeting) async -> CallDetails { known.withLock { $0 } ?? CallDetails(call: call) }
    func suggestedProject(for meeting: DetectedMeeting?, event: CalendarEvent?) -> UUID? {
        guard let title = event?.title ?? meeting?.title else { return nil }
        return places.withLock { $0[title] }
    }
    func suggestedEvent(for meeting: DetectedMeeting?) -> CalendarEvent? { suggested.withLock { $0 } }
    func link(to event: CalendarEvent?) { links.withLock { $0.append(event) } }
    /// What this Mac cannot hear.
    let unknownLanguages = MutexBox<Set<String>>([])
    func setLanguage(_ locale: String) -> Bool {
        languages.withLock { $0.append(locale) }
        return !unknownLanguages.withLock { $0.contains(locale) }
    }
    func setProject(_ id: UUID?) { moves.withLock { $0.append(id) } }
    func start(_ meeting: DetectedMeeting?, event: CalendarEvent?, project: UUID?) async -> UUID {
        await whileStarting.withLock { $0 }?()
        starts.withLock { $0.append(Start(call: meeting, event: event, project: project)) }
        return startedID
    }
    func stop() { stops.withLock { $0 += 1 } }
    func takeShot() {}
    func setSnapshots(_ isOn: Bool) { snapshots.withLock { $0.append(isOn) } }
    func ask(_ question: String, about meetingID: UUID) -> AsyncThrowingStream<String, any Error> { answers(question) }
    func summarize(meetingID: UUID) {}
}

/// An answer that a test writes word by word.
final class HeldAnswer: Sendable {
    let stream: AsyncThrowingStream<String, any Error>
    private let continuation: AsyncThrowingStream<String, any Error>.Continuation
    let isCancelled = MutexBox(false)

    init() {
        (stream, continuation) = AsyncThrowingStream<String, any Error>.makeStream()
        continuation.onTermination = { [isCancelled] in if case .cancelled = $0 { isCancelled.withLock { $0 = true } } }
    }

    func write(_ text: String) { continuation.yield(text) }
    func finish(_ text: String) {
        continuation.yield(text)
        continuation.finish()
    }
    func fail(_ error: any Error) { continuation.finish(throwing: error) }
}

/// Nothing was asked yet, and every question is written down.
final class AskedPermissions: PermissionsService {
    let requests = MutexBox<[PermissionKind]>([])
    func status(of kind: PermissionKind) -> PermissionStatus { .notDetermined }
    func request(_ kind: PermissionKind) -> PermissionStatus {
        requests.withLock { $0.append(kind) }
        return .granted
    }
    func openSettings(for kind: PermissionKind) {}
}

/// Refuses reminders until somebody asks for the permission.
final class LockedReminders: CalendarService, PermissionsService {
    private struct Denied: LocalizedError { var errorDescription: String? { "Access to Reminders is off." } }

    let created = MutexBox<[String]>([])
    private let isAllowed = MutexBox(false)

    func events(from start: Date, to end: Date) -> [CalendarEvent] { [] }
    func addReminder(title: String, notes: String?, due: Date?) throws {
        guard isAllowed.withLock({ $0 }) else { throw Denied() }
        created.withLock { $0.append(title) }
    }
    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }

    func status(of kind: PermissionKind) -> PermissionStatus { isAllowed.withLock { $0 } ? .granted : .notDetermined }
    func request(_ kind: PermissionKind) -> PermissionStatus {
        isAllowed.withLock { $0 = true }
        return .granted
    }
    func openSettings(for kind: PermissionKind) {}
}

/// Waits for work that other tasks finish, without a fixed pause.
@MainActor
func eventually(_ condition: () async -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
    for _ in 0..<5_000 {
        if await condition() { return }
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(2))
    }
    Issue.record("It never happened", sourceLocation: sourceLocation)
}
