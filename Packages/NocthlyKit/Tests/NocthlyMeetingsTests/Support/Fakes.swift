import Foundation
import NocthlyCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import NocthlyMeetings

struct FakeFailure: Error {}

final class FakeTranscriber: MeetingTranscribing {
    private struct State: Sendable {
        var requests: [TranscriptionRequest] = []
        var continuation: AsyncThrowingStream<TranscriptionUpdate, any Error>.Continuation?
        var cancelled = 0
    }
    private let state = MutexBox(State())

    var requests: [TranscriptionRequest] { state.withLock { $0.requests } }
    var cancelled: Int { state.withLock { $0.cancelled } }

    func transcribe(_ request: TranscriptionRequest) -> AsyncThrowingStream<TranscriptionUpdate, any Error> {
        let (stream, continuation) = AsyncThrowingStream<TranscriptionUpdate, any Error>.makeStream()
        continuation.onTermination = { [weak self] reason in
            if case .cancelled = reason { self?.state.withLock { $0.cancelled += 1 } }
        }
        state.withLock {
            $0.requests.append(request)
            $0.continuation = continuation
        }
        return stream
    }

    func send(_ update: TranscriptionUpdate) { _ = state.withLock { $0.continuation }?.yield(update) }
    func fail(_ error: any Error) { state.withLock { $0.continuation }?.finish(throwing: error) }
    func finish() { state.withLock { $0.continuation }?.finish() }

    func say(_ source: AudioSource, _ text: String, at start: TimeInterval, for length: TimeInterval = 3, speaker: String? = nil) {
        send(.transcript(TranscriptEvent(source: source, speaker: speaker, text: text, start: start, end: start + length, isFinal: true)))
    }

    func guess(_ source: AudioSource, _ text: String, at start: TimeInterval, for length: TimeInterval = 2) {
        send(.transcript(TranscriptEvent(source: source, text: text, start: start, end: start + length, isFinal: false)))
    }
}

/// Still has something to deliver when the meeting ends.
struct FinishingTranscriber: TranscriptionFinishing {
    let base: FakeTranscriber
    let lastWords: TranscriptEvent

    func transcribe(_ request: TranscriptionRequest) -> AsyncThrowingStream<TranscriptionUpdate, any Error> {
        base.transcribe(request)
    }

    /// Delivers a lot at once, so that whoever listens is still reading when this returns.
    func finish() async {
        for _ in 0..<200 { base.guess(lastWords.source, "hum", at: lastWords.start) }
        base.send(.transcript(lastWords))
        base.finish()
    }
}

final class FakeDetector: MeetingDetecting {
    private let continuations = MutexBox<[UUID: AsyncStream<DetectedMeeting?>.Continuation]>([:])
    private let opened = MutexBox(0)

    var listeners: Int { continuations.withLock { $0.count } }
    var timesOpened: Int { opened.withLock { $0 } }

    func meetings() -> AsyncStream<DetectedMeeting?> {
        let (stream, continuation) = AsyncStream<DetectedMeeting?>.makeStream()
        let id = UUID()
        continuation.onTermination = { [weak self] _ in self?.continuations.withLock { _ = $0.removeValue(forKey: id) } }
        continuations.withLock { $0[id] = continuation }
        opened.withLock { $0 += 1 }
        return stream
    }

    func detect(_ call: DetectedMeeting?) { for listener in continuations.withLock({ Array($0.values) }) { listener.yield(call) } }
}

/// Answers with a closure and remembers every request.
final class FakeText: TextGenerating {
    struct Request: Sendable {
        var system: String
        var prompt: String
        var purpose: ModelPurpose
    }
    typealias Handler = @Sendable (Request) async throws -> String

    private let handler: MutexBox<Handler>
    private let log = MutexBox<[Request]>([])

    init(_ handler: @escaping Handler = { _ in throw AgentError.unavailable("no model") }) { self.handler = MutexBox(handler) }

    var requests: [Request] { log.withLock { $0 } }
    func requests(for purpose: ModelPurpose) -> [Request] { requests.filter { $0.purpose == purpose } }
    func answer(_ handler: @escaping Handler) { self.handler.withLock { $0 = handler } }

    func generate(system: String, prompt: String, images: [ImageAttachment], purpose: ModelPurpose) async throws -> String {
        let request = Request(system: system, prompt: prompt, purpose: purpose)
        log.withLock { $0.append(request) }
        return try await handler.withLock { $0 }(request)
    }

    func streamText(system: String, prompt: String, images: [ImageAttachment], purpose: ModelPurpose) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let text = try await self.generate(system: system, prompt: prompt, images: images, purpose: purpose)
                    continuation.yield(String(text.prefix(text.count / 2)))
                    continuation.yield(text)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

final class FakeMeetings: MeetingsRepository {
    private let items = MutexBox<[UUID: MeetingRecord]>([:])
    private let failing = MutexBox(false)
    private let broadcaster = ChangeBroadcaster<Void>()
    let root = FileManager.default.temporaryDirectory.appending(path: "nocthly-tests-\(UUID().uuidString)")

    init(_ records: [MeetingRecord] = []) { for record in records { items.withLock { $0[record.meeting.id] = record } } }
    deinit { try? FileManager.default.removeItem(at: root) }

    var isFailing: Bool {
        get { failing.withLock { $0 } }
        set { failing.withLock { $0 = newValue } }
    }
    var all: [MeetingRecord] { items.withLock { Array($0.values) } }
    subscript(id: UUID) -> MeetingRecord? { items.withLock { $0[id] } }

    /// Like a database that refuses to write from a cancelled task.
    private func check() throws {
        try Task.checkCancellation()
        if isFailing { throw FakeFailure() }
    }

    func meetings(limit: Int) async throws -> [Meeting] {
        Array(items.withLock { $0.values.map(\.meeting) }.sorted { $0.startedAt > $1.startedAt }.prefix(limit))
    }
    func record(id: UUID) async throws -> MeetingRecord? { items.withLock { $0[id] } }
    func save(_ meeting: Meeting) async throws {
        try check()
        items.withLock { $0[meeting.id, default: MeetingRecord(meeting: meeting)].meeting = meeting }
        broadcaster.send(())
    }
    func append(_ segments: [TranscriptSegment], to meetingID: UUID) async throws {
        try check()
        items.withLock { $0[meetingID]?.segments += segments }
        broadcaster.send(())
    }
    func save(_ insight: MeetingInsight, in meetingID: UUID) async throws {
        try check()
        items.withLock {
            if let index = $0[meetingID]?.insights.firstIndex(where: { $0.id == insight.id }) { $0[meetingID]?.insights[index] = insight }
            else { $0[meetingID]?.insights.append(insight) }
        }
        broadcaster.send(())
    }
    func save(_ shot: MeetingShot, in meetingID: UUID) async throws {
        try check()
        items.withLock { $0[meetingID]?.shots.append(shot) }
        broadcaster.send(())
    }
    func deleteShot(id: UUID, from meetingID: UUID) async throws {
        try check()
        items.withLock { $0[meetingID]?.shots.removeAll { $0.id == id } }
        broadcaster.send(())
    }
    func delete(id: UUID) async throws {
        items.withLock { $0[id] = nil }
        try? FileManager.default.removeItem(at: folder(for: id))
        broadcaster.send(())
    }
    func search(_ query: String, limit: Int) async throws -> [(meeting: Meeting, segment: TranscriptSegment)] { [] }
    func folder(for meetingID: UUID) -> URL { root.appending(path: meetingID.uuidString) }
    func changes() -> AsyncStream<Void> { broadcaster.stream() }
}

final class FakeNotes: NotesRepository {
    private let items = MutexBox<[Note]>([])
    let isFailing = MutexBox(false)
    var all: [Note] { items.withLock { $0 } }
    func notes() async throws -> [Note] { all }
    func note(id: UUID) async throws -> Note? { all.first { $0.id == id } }
    func save(_ note: Note) async throws {
        if isFailing.withLock({ $0 }) { throw FakeFailure() }
        items.withLock { list in
            list.removeAll { $0.id == note.id }
            list.append(note)
        }
    }
    func delete(id: UUID) async throws { items.withLock { $0.removeAll { $0.id == id } } }
    func search(_ query: String, limit: Int) async throws -> [NoteSearchHit] { [] }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

final class FakeCapture: CaptureService {
    struct State: Sendable {
        var windows: [CapturableWindow] = []
        var image = Data()
        var text = ""
        var fails = false
        var attempts = 0
        var targets: [CaptureTarget] = []
        var recognitions = 0
    }
    let state = MutexBox(State())
    init(windows: [CapturableWindow] = []) { state.withLock { $0.windows = windows } }

    /// The next images: one grey value for each cell, see `FakeScreen`.
    func show(_ image: Data, text: String) {
        state.withLock {
            $0.image = image
            $0.text = text
        }
    }
    func windows() async throws -> [CapturableWindow] {
        try state.withLock { state in
            state.attempts += 1
            if state.fails { throw FakeFailure() }
            return state.windows
        }
    }
    func screenshot(_ target: CaptureTarget, showsCursor: Bool) async throws -> Data {
        state.withLock {
            $0.targets.append(target)
            return $0.image
        }
    }
    func recognizeText(in imageData: Data) async throws -> String {
        state.withLock {
            $0.recognitions += 1
            return $0.text
        }
    }
    func startRecording(_ target: CaptureTarget, settings: AppSettings.Capture) async throws {}
    func stopRecording() async throws -> CaptureItem { throw FakeFailure() }
    func recordingState() -> AsyncStream<RecordingState> { AsyncStream { $0.finish() } }
}

/// Images are the thumbnail itself, so tests draw them cell by cell.
enum FakeScreen {
    static let tools = MeetingScreenTools(
        thumbnail: { data, width, height in data.count == width * height ? [UInt8](data) : nil },
        display: { $0 == nil ? 1 : 2 }
    )

    static func image(_ grey: (_ column: Int, _ row: Int) -> UInt8) -> Data {
        var data = Data()
        for row in 0..<PerceptualHash.height { for column in 0..<PerceptualHash.width { data.append(grey(column, row)) } }
        return data
    }

    /// A slide: lines of "text" whose pattern depends on the seed.
    static func slide(_ seed: Int) -> Data {
        image { column, row in
            let value: Int = row % 3 == 0 ? 240 : (column * 7 + row * 13) * (seed * 31 + 5) % 200
            return UInt8(value)
        }
    }
}

struct FakeCalendar: CalendarService {
    var items: [CalendarEvent] = []
    var error: (any Error)?
    func events(from start: Date, to end: Date) async throws -> [CalendarEvent] {
        if let error { throw error }
        return items
    }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
    func addReminder(title: String, notes: String?, due: Date?) async throws {}
}
