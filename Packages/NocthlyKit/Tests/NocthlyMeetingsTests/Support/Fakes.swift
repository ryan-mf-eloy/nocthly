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
        var warmUps: [TranscriptionRequest] = []
        var continuation: AsyncThrowingStream<TranscriptionUpdate, any Error>.Continuation?
        var cancelled = 0
        var languages: [String] = []
    }
    private let state = MutexBox(State())

    var requests: [TranscriptionRequest] { state.withLock { $0.requests } }
    var warmUps: [TranscriptionRequest] { state.withLock { $0.warmUps } }
    var cancelled: Int { state.withLock { $0.cancelled } }

    /// Asked for while it runs. `changing` is what a change waits for.
    var languages: [String] { state.withLock { $0.languages } }
    let changing = MutexBox<@Sendable (String, @Sendable (Double?) -> Void) async throws -> Void>({ _, _ in })

    func setLanguage(_ locale: String, progress: @escaping @Sendable (Double?) -> Void) async throws {
        state.withLock { $0.languages.append(locale) }
        try await changing.withLock { $0 }(locale, progress)
    }

    func warmUp(_ request: TranscriptionRequest) { state.withLock { $0.warmUps.append(request) } }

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

    func setLanguage(_ locale: String, progress: @escaping @Sendable (Double?) -> Void) async throws {
        try await base.setLanguage(locale, progress: progress)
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

final class FakeGlossary: GlossaryRepository {
    private let items: MutexBox<[GlossaryTerm]>
    private let broadcaster = ChangeBroadcaster<Void>()

    init(_ terms: [GlossaryTerm]) { items = MutexBox(terms) }

    func terms(in projectID: UUID?) async throws -> [GlossaryTerm] {
        items.withLock { $0.filter { projectID == nil || $0.projectID == nil || $0.projectID == projectID } }
    }
    func save(_ term: GlossaryTerm) async throws {
        items.withLock { $0.append(term) }
        broadcaster.send(())
    }
    func delete(id: UUID) async throws {
        items.withLock { $0.removeAll { $0.id == id } }
        broadcaster.send(())
    }
    func changes() -> AsyncStream<Void> { broadcaster.stream() }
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
    /// How many times each meeting was written whole.
    let writes = MutexBox<[UUID: Int]>([:])
    var all: [MeetingRecord] { items.withLock { Array($0.values) } }
    subscript(id: UUID) -> MeetingRecord? { items.withLock { $0[id] } }

    /// Like a database that refuses to write from a cancelled task.
    private func check() throws {
        try Task.checkCancellation()
        if isFailing { throw FakeFailure() }
    }

    func meetings(in projectID: UUID?, limit: Int) async throws -> [Meeting] {
        Array(items.withLock { $0.values.map(\.meeting) }.sorted { $0.startedAt > $1.startedAt }.prefix(limit))
    }
    func record(id: UUID) async throws -> MeetingRecord? { items.withLock { $0[id] } }
    func save(_ meeting: Meeting) async throws {
        try check()
        items.withLock { all in
            var saved = meeting
            // As the real one: moving it is another call, and so is its event.
            if let known = all[meeting.id] { (saved.projectID, saved.event) = (known.meeting.projectID, known.meeting.event) }
            all[meeting.id, default: MeetingRecord(meeting: saved)].meeting = saved
        }
        writes.withLock { $0[meeting.id, default: 0] += 1 }
        broadcaster.send(())
    }
    func link(_ id: UUID, to event: CalendarEvent?) async throws {
        try check()
        items.withLock { $0[id]?.meeting.link(to: event) }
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
    func deleteInsight(id: UUID, from meetingID: UUID) async throws {
        try check()
        items.withLock { $0[meetingID]?.insights.removeAll { $0.id == id } }
        broadcaster.send(())
    }
    func deleteShot(id: UUID, from meetingID: UUID) async throws {
        try check()
        items.withLock { $0[meetingID]?.shots.removeAll { $0.id == id } }
        broadcaster.send(())
    }
    func move(_ id: UUID, to project: UUID?) throws {
        try check()
        items.withLock { $0[id]?.meeting.projectID = project }
        broadcaster.send(())
    }
    func delete(id: UUID) async throws {
        items.withLock { $0[id] = nil }
        try? FileManager.default.removeItem(at: folder(for: id))
        broadcaster.send(())
    }
    func search(_ query: String, in projectID: UUID?, limit: Int) async throws -> [(meeting: Meeting, segment: TranscriptSegment)] { [] }
    func folder(for meetingID: UUID) -> URL { root.appending(path: meetingID.uuidString) }
    func changes() -> AsyncStream<Void> { broadcaster.stream() }
}

struct FakeProjects: ProjectsRepository {
    let meetings: FakeMeetings
    func projects() async throws -> [Project] { [] }
    func project(id: UUID) async throws -> Project? { nil }
    func save(_ project: Project) async throws {}
    func delete(id: UUID) async throws {}
    func items(in projectID: UUID, limit: Int) async throws -> [ProjectItem] { [] }
    func assign(_ item: ProjectItemID, to projectID: UUID?) async throws {
        if case .meeting(let id) = item { try meetings.move(id, to: projectID) }
    }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

final class FakeNotes: NotesRepository {
    private let items = MutexBox<[Note]>([])
    let isFailing = MutexBox(false)
    var all: [Note] { items.withLock { $0 } }
    func notes(in projectID: UUID?) async throws -> [Note] { all }
    func note(id: UUID) async throws -> Note? { all.first { $0.id == id } }
    func save(_ note: Note) async throws {
        if isFailing.withLock({ $0 }) { throw FakeFailure() }
        items.withLock { list in
            list.removeAll { $0.id == note.id }
            list.append(note)
        }
    }
    func delete(id: UUID) async throws { items.withLock { $0.removeAll { $0.id == id } } }
    func search(_ query: String, in projectID: UUID?, limit: Int) async throws -> [NoteSearchHit] { [] }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

final class FakeCapture: CaptureService {
    struct State: Sendable {
        var windows: [WindowSnapshot] = []
        var canSee = true
        var picture = FakePicture()
        /// In the shared part, and in the rest of the window.
        var text = "", around = ""
        var fails = false
        var glances = 0
        var targets: [CaptureTarget] = []
        var recognitions = 0
    }
    let state = MutexBox(State())
    init(windows: [WindowSnapshot] = []) { state.withLock { $0.windows = windows } }

    /// The next images.
    func show(_ picture: FakePicture, text: String, around: String = "") {
        state.withLock { ($0.picture, $0.text, $0.around) = (picture, text, around) }
    }

    /// Images are their own size and grey values, so tests draw them pixel by pixel.
    var tools: MeetingScreenTools {
        MeetingScreenTools(
            canSee: { [state] in state.withLock { $0.canSee } }, windows: { [state] in state.withLock { $0.windows } },
            glance: { [state] _, _ in
                try state.withLock { state in
                    state.glances += 1
                    if state.fails { throw FakeFailure() }
                    return state.picture.image
                }
            },
            thumbnail: { data, width, height in FakePicture(data).map(\.image).flatMap { $0.width == width && $0.height == height ? $0 : nil } },
            crop: { data, area in FakePicture(data)?.part(area).data }, display: { $0 == nil ? 1 : 2 }
        )
    }

    func windows() async throws -> [CapturableWindow] { [] }
    func screenshot(_ target: CaptureTarget, showsCursor: Bool) async throws -> Data {
        state.withLock {
            $0.targets.append(target)
            return $0.picture.data
        }
    }
    func recognizeText(in imageData: Data) async throws -> String {
        state.withLock {
            $0.recognitions += 1
            return imageData == $0.picture.data ? $0.around + "\n" + $0.text : $0.text
        }
    }
    func startRecording(_ target: CaptureTarget, settings: AppSettings.Capture) async throws {}
    func stopRecording() async throws -> CaptureItem { throw FakeFailure() }
    func recordingState() -> AsyncStream<RecordingState> { AsyncStream { $0.finish() } }
}

/// A drawing of a meeting window.
struct FakePicture: Hashable, Sendable {
    private(set) var width = 0, height = 0
    private var pixels: [UInt8] = []

    init() {}
    init(width: Int = 400, height: Int = 260, tone: UInt8) {
        self.width = width
        self.height = height
        pixels = Array(repeating: tone, count: width * height)
    }
    init?(_ data: Data) {
        let bytes = [UInt8](data)
        guard bytes.count > 4 else { return nil }
        width = Int(bytes[0]) << 8 + Int(bytes[1])
        height = Int(bytes[2]) << 8 + Int(bytes[3])
        pixels = Array(bytes[4...])
    }

    var data: Data {
        width == 0 ? Data() : Data([UInt8(width >> 8), UInt8(width & 255), UInt8(height >> 8), UInt8(height & 255)] + pixels)
    }
    var image: GreyImage { GreyImage(width: width, height: height, pixels: pixels) ?? GreyImage(width: 1, height: 1, pixels: [0])! }

    func part(_ area: CGRect) -> FakePicture {
        let columns = Int((area.minX * Double(width)).rounded())..<Int((area.maxX * Double(width)).rounded())
        let rows = Int((area.minY * Double(height)).rounded())..<Int((area.maxY * Double(height)).rounded())
        var part = FakePicture(width: columns.count, height: rows.count, tone: 0)
        part.pixels = rows.flatMap { row in columns.map { pixels[row * width + $0] } }
        return part
    }

    mutating func draw(_ area: PixelArea, _ tone: (_ column: Int, _ row: Int) -> Int) {
        for row in 0..<area.height {
            for column in 0..<area.width {
                pixels[(area.y + row) * width + area.x + column] = UInt8(min(max(tone(column, row), 0), 255))
            }
        }
    }

    /// Lines of letters over flat paper. Each seed writes something else.
    mutating func write(_ seed: Int, in area: PixelArea, paper: Int = 250, ink: Int = 20) {
        draw(area) { column, row in
            let line = row / 14, isLetter = row % 14 >= 6 && row % 14 < 12
            let length = area.width * (40 + (line * 29 + seed * 53) % 50) / 100
            guard isLetter, line > 0, row < area.height - 10, column > 12, column < length else { return paper }
            return (column * (3 + seed % 4) + line * 7 + seed * 11) % 7 < 3 ? ink : paper
        }
    }

    /// Somebody in front of a camera: every tone, no hard edge, and never still.
    mutating func film(_ seed: Int, moment: Int = 0, in area: PixelArea) {
        draw(area) { column, row in
            let x = Double(column + moment * 9) / Double(area.width), y = Double(row + moment * 5) / Double(area.height)
            return Int(120 + 70 * sin(x * 7 + Double(seed)) + 60 * cos(y * 6 + Double(seed) * 2))
        }
    }

    // MARK: Windows

    static let stage = PixelArea(x: 8, y: 20, width: 300, height: 180)

    /// Somebody shares; cameras on the right, controls below.
    static func share(_ seed: Int, moment: Int = 0, background: UInt8 = 32) -> FakePicture {
        var picture = FakePicture(tone: background)
        picture.write(seed, in: stage)
        for index in 0..<3 { picture.film(index, moment: moment, in: PixelArea(x: 320, y: 20 + index * 60, width: 72, height: 50)) }
        for index in 0..<5 { picture.draw(PixelArea(x: 130 + index * 30, y: 225, width: 20, height: 20)) { _, _ in 90 } }
        return picture
    }

    /// Nobody shares.
    static func gallery(moment: Int = 0) -> FakePicture {
        var picture = FakePicture(tone: 32)
        for index in 0..<4 {
            picture.film(index, moment: moment, in: PixelArea(x: 8 + (index % 2) * 194, y: 12 + (index / 2) * 104, width: 190, height: 98))
        }
        return picture
    }

    /// One person talks, everybody listens.
    static func speaker(moment: Int = 0) -> FakePicture {
        var picture = FakePicture(tone: 32)
        picture.film(1, moment: moment, in: PixelArea(x: 8, y: 12, width: 384, height: 204))
        return picture
    }
}

struct FakeCalendar: CalendarService {
    var items: [CalendarEvent] = []
    var error: (any Error)?
    /// Answers only when nobody waits any more.
    var isStuck = false
    var wait: @Sendable () async -> Void = {}
    func events(from start: Date, to end: Date) async throws -> [CalendarEvent] {
        await wait()
        if let error { throw error }
        if isStuck { try await Task.sleep(for: .seconds(3600)) }
        return items
    }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
    func addReminder(title: String, notes: String?, due: Date?) async throws {}
}
