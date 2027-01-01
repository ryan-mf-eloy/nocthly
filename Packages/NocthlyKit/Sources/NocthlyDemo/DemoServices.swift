import Foundation
import NocthlyCore

extension AppServices {
    /// In-memory services with sample data. Nothing leaves the process.
    /// - Parameter isEmpty: starts without any content, for empty states.
    @MainActor
    public static func demo(isEmpty: Bool = false) -> AppServices {
        let approvals = ApprovalQueue()
        let notes = DemoNotes(isEmpty ? [] : DemoData.notes), conversations = DemoConversations(isEmpty: isEmpty)
        let meetings = DemoMeetings(isEmpty ? [] : [
            DemoData.record, MeetingRecord(meeting: DemoData.pastMeeting, segments: DemoData.segments, insights: DemoData.insights),
        ])
        var services = AppServices(
            notes: notes,
            conversations: conversations,
            meetings: meetings,
            captures: DemoCaptures(),
            projects: DemoProjects(isEmpty ? [] : DemoData.projects, notes: notes, conversations: conversations, meetings: meetings),
            clips: DemoClips(isEmpty ? [] : DemoData.clips),
            clipboard: DemoClipboard(ClipboardStatus(state: isEmpty ? .off : .watching)),
            media: DemoMedia(isEmpty ? nil : DemoData.song),
            connections: DemoConnections(isEmpty ? [] : DemoData.connections),
            assistant: DemoAssistant(),
            text: DemoText(),
            backends: [
                DemoBackend(id: .anthropicAPI, state: .ready(detail: nil)),
                DemoBackend(id: .openAIAPI, state: .needsKey),
                DemoBackend(id: .geminiAPI, state: .needsKey),
                DemoBackend(id: .claudeCLI, state: .ready(detail: "Max")),
                DemoBackend(id: .codexCLI, state: .needsLogin(command: "codex login")),
                DemoBackend(id: .antigravityCLI, state: .notInstalled(installHint: "https://antigravity.google")),
                DemoBackend(id: .appleOnDevice, state: .ready(detail: nil)),
            ],
            meetingControl: DemoMeetingControl(live: isEmpty ? nil : DemoData.live),
            capture: DemoCapture(),
            calendar: DemoCalendar(isEmpty ? [] : DemoData.events, accounts: isEmpty ? [] : DemoData.calendars),
            permissions: DemoPermissions(),
            secrets: InMemorySecretStore(isEmpty ? [:] : ["anthropicAPI": "demo"]),
            approvals: approvals,
            system: DemoSystem(),
            noteImages: DemoNoteImages(),
            storage: DemoStorage(),
            eraser: DemoEraser(isEmpty: isEmpty),
            updates: DemoUpdates(),
            handoff: AssistantHandoff()
        )
        services.exporter = DemoExporter()
        services.files = DemoFiles()
        services.attachments = DemoAttachments()
        services.dictation = DemoDictation()
        services.transcriptionKeys = DemoTranscriptionKeys()
        if let calendar = services.calendar as? DemoCalendar {
            services.calendarDesk = CalendarDesk(calendar, own: DemoCalendarSignIn(calendar), permissions: services.permissions)
        }
        services.linkPreviews = DemoLinkPreviews(isEmpty ? [:] : DemoData.sites)
        services.glossary = DemoGlossary(isEmpty ? [] : DemoData.terms)
        services.memories = DemoMemories(isEmpty ? [] : DemoData.memories)
        services.knowledge = DemoKnowledge(isEmpty ? [] : DemoData.knowledge)
        services.skills = DemoSkills(isEmpty ? [] : DemoData.skills)
        return services
    }
}

public final class DemoNotes: NotesRepository {
    private let items: MutexBox<[UUID: Note]>
    private let broadcaster = ChangeBroadcaster<Void>()
    public init(_ notes: [Note]) { items = MutexBox(Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })) }
    public func notes(in projectID: UUID?) -> [Note] {
        items.withLock { Array($0.values) }.filter { projectID == nil || $0.projectID == projectID }.sorted { ($0.isPinned ? 1 : 0, $0.updatedAt) > ($1.isPinned ? 1 : 0, $1.updatedAt) }
    }
    public func note(id: UUID) -> Note? { items.withLock { $0[id] } }
    /// One that exists keeps its project, here and below: only `ProjectsRepository.assign` moves it.
    public func save(_ note: Note) {
        items.withLock { all in
            var note = note
            if let known = all[note.id] { note.projectID = known.projectID }
            all[note.id] = note
        }
        broadcaster.send(())
    }
    func move(_ id: UUID, to projectID: UUID?) { items.withLock { $0[id]?.projectID = projectID }; broadcaster.send(()) }
    public func delete(id: UUID) { items.withLock { $0[id] = nil }; broadcaster.send(()) }
    public func search(_ query: String, in projectID: UUID?, limit: Int) -> [NoteSearchHit] {
        notes(in: projectID).filter { $0.body.localizedCaseInsensitiveContains(query) }.prefix(limit).map { NoteSearchHit(note: $0, snippet: String($0.body.prefix(80))) }
    }
    public func changes() -> AsyncStream<Void> { broadcaster.stream() }
}

public final class DemoConversations: ConversationsRepository {
    private let items: MutexBox<[UUID: Conversation]>
    private let stored: MutexBox<[UUID: [ChatMessage]]>
    private let broadcaster = ChangeBroadcaster<Void>()
    public init(isEmpty: Bool) {
        items = MutexBox(isEmpty ? [:] : [DemoData.conversationID: DemoData.conversation])
        stored = MutexBox(isEmpty ? [:] : [DemoData.conversationID: DemoData.messages])
    }
    public func conversations(in projectID: UUID?, limit: Int) -> [Conversation] {
        Array(items.withLock { Array($0.values) }.filter { projectID == nil || $0.projectID == projectID }.sorted { $0.updatedAt > $1.updatedAt }.prefix(limit))
    }
    public func conversation(id: UUID) -> Conversation? { items.withLock { $0[id] } }
    public func save(_ conversation: Conversation) {
        items.withLock { all in
            var conversation = conversation
            if let known = all[conversation.id] { conversation.projectID = known.projectID }
            all[conversation.id] = conversation
        }
        broadcaster.send(())
    }
    func move(_ id: UUID, to projectID: UUID?) { items.withLock { $0[id]?.projectID = projectID }; broadcaster.send(()) }
    public func delete(id: UUID) {
        items.withLock { $0[id] = nil }
        stored.withLock { $0[id] = nil }
        broadcaster.send(())
    }
    public func messages(in conversationID: UUID) -> [ChatMessage] { stored.withLock { $0[conversationID] ?? [] } }
    public func save(_ message: ChatMessage, in conversationID: UUID) {
        stored.withLock { all in
            var list = all[conversationID] ?? []
            if let index = list.firstIndex(where: { $0.id == message.id }) { list[index] = message } else { list.append(message) }
            all[conversationID] = list
        }
        broadcaster.send(())
    }
    public func rewind(_ conversationID: UUID, before messageID: UUID) {
        let didCut = stored.withLock { all in
            guard let list = all[conversationID], let cut = list.firstIndex(where: { $0.id == messageID }) else { return false }
            all[conversationID] = Array(list[..<cut])
            return true
        }
        guard didCut else { return }
        items.withLock { $0[conversationID]?.backendSessionID = nil }
        broadcaster.send(())
    }
    public func changes() -> AsyncStream<Void> { broadcaster.stream() }
}

public final class DemoMeetings: MeetingsRepository {
    private let items: MutexBox<[UUID: MeetingRecord]>
    private let broadcaster = ChangeBroadcaster<Void>()
    public init(_ records: [MeetingRecord]) { items = MutexBox(Dictionary(uniqueKeysWithValues: records.map { ($0.meeting.id, $0) })) }
    public func meetings(in projectID: UUID?, limit: Int) -> [Meeting] {
        Array(items.withLock { $0.values.map(\.meeting) }.filter { projectID == nil || $0.projectID == projectID }.sorted { $0.startedAt > $1.startedAt }.prefix(limit))
    }
    public func record(id: UUID) -> MeetingRecord? { items.withLock { $0[id] } }
    public func save(_ meeting: Meeting) {
        items.withLock { all in
            var meeting = meeting
            if let known = all[meeting.id] { (meeting.projectID, meeting.event) = (known.meeting.projectID, known.meeting.event) }
            all[meeting.id, default: MeetingRecord(meeting: meeting)].meeting = meeting
        }
        broadcaster.send(())
    }
    func move(_ id: UUID, to projectID: UUID?) { items.withLock { $0[id]?.meeting.projectID = projectID }; broadcaster.send(()) }
    public func link(_ id: UUID, to event: CalendarEvent?) { items.withLock { $0[id]?.meeting.link(to: event) }; broadcaster.send(()) }
    public func append(_ segments: [TranscriptSegment], to meetingID: UUID) {
        items.withLock { $0[meetingID]?.segments += segments }
        broadcaster.send(())
    }
    public func save(_ insight: MeetingInsight, in meetingID: UUID) {
        items.withLock { all in
            guard var record = all[meetingID] else { return }
            record.insights.removeAll { $0.id == insight.id }
            record.insights.append(insight)
            all[meetingID] = record
        }
        broadcaster.send(())
    }
    public func save(_ shot: MeetingShot, in meetingID: UUID) { items.withLock { $0[meetingID]?.shots.append(shot) }; broadcaster.send(()) }
    public func deleteInsight(id: UUID, from meetingID: UUID) {
        items.withLock { $0[meetingID]?.insights.removeAll { $0.id == id } }
        broadcaster.send(())
    }
    public func delete(id: UUID) { items.withLock { $0[id] = nil }; broadcaster.send(()) }
    public func deleteShot(id: UUID, from meetingID: UUID) {
        items.withLock { $0[meetingID]?.shots.removeAll { $0.id == id } }
        broadcaster.send(())
    }
    public func search(_ query: String, in projectID: UUID?, limit: Int) -> [(meeting: Meeting, segment: TranscriptSegment)] {
        let records = items.withLock { Array($0.values) }.filter { projectID == nil || $0.meeting.projectID == projectID }
            .sorted { $0.meeting.startedAt > $1.meeting.startedAt }
        return Array(records.flatMap { record in
            record.segments.filter { $0.text.localizedCaseInsensitiveContains(query) }.map { (meeting: record.meeting, segment: $0) }
        }.prefix(limit))
    }
    public func folder(for meetingID: UUID) -> URL { FileManager.default.temporaryDirectory.appending(path: "nocthly-demo/\(meetingID)") }
    public func changes() -> AsyncStream<Void> { broadcaster.stream() }
}

public final class DemoCaptures: CapturesRepository {
    private let items = MutexBox<[CaptureItem]>([])
    private let broadcaster = ChangeBroadcaster<Void>()
    public init() {}
    public func captures(limit: Int) -> [CaptureItem] { Array(items.withLock { $0 }.sorted { $0.createdAt > $1.createdAt }.prefix(limit)) }
    public func save(_ item: CaptureItem) { items.withLock { list in list.removeAll { $0.id == item.id }; list.append(item) }; broadcaster.send(()) }
    public func delete(id: UUID, deletingFile: Bool) { items.withLock { $0.removeAll { $0.id == id } }; broadcaster.send(()) }
    public func changes() -> AsyncStream<Void> { broadcaster.stream() }
}

public final class DemoConnections: ConnectionManaging {
    private let items: MutexBox<[ConnectionState]>
    private let broadcaster = ChangeBroadcaster<[ConnectionState]>()
    public init(_ states: [ConnectionState]) { items = MutexBox(states) }
    public func states() -> AsyncStream<[ConnectionState]> { broadcaster.stream(startingWith: items.withLock { $0 }) }
    public func currentStates() -> [ConnectionState] { items.withLock { $0 } }
    private func update(_ body: (inout [ConnectionState]) -> Void) {
        items.withLock { body(&$0) }
        broadcaster.send(items.withLock { $0 })
    }
    public func save(_ config: ConnectionConfig, secret: String?) {
        update { list in
            if let index = list.firstIndex(where: { $0.id == config.id }) { list[index].config = config } else { list.append(ConnectionState(config: config, status: .connected(toolCount: 0))) }
        }
    }
    public func remove(id: UUID) { update { $0.removeAll { $0.id == id } } }
    public func connect(id: UUID) { setStatus(.connected(toolCount: 1), id: id) }
    public func disconnect(id: UUID) { setStatus(.disconnected, id: id) }
    private func setStatus(_ status: ConnectionStatus, id: UUID) {
        update { list in if let index = list.firstIndex(where: { $0.id == id }) { list[index].status = status } }
    }
    public func appResource(uri: String, connectionID: UUID) -> AppResource {
        AppResource(html: "<!doctype html><body style='font:13px -apple-system;color:white'>MCP App</body>")
    }
    public func callFromApp(tool: String, arguments: JSONValue, connectionID: UUID) -> ToolResult { .text("ok", callID: "app") }
    public func tools() -> [ToolDescriptor] { items.withLock { $0.flatMap(\.tools) } }
    public func call(_ call: ToolCall) -> ToolResult { DemoData.searchResult }
}

public struct DemoAssistant: AssistantService {
    public init() {}
    public func send(_ text: String, in conversationID: UUID, context: AssistantContext) -> AsyncThrowingStream<AssistantUpdate, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                let call = ToolCall(id: "call_1", name: "notion_search", arguments: ["query": .string(text)])
                continuation.yield(.toolStarted(call, DemoData.notionTool))
                try? await Task.sleep(for: .milliseconds(900))
                continuation.yield(.toolFinished(DemoData.searchResult, DemoData.listWidget))
                var message = ChatMessage(role: .assistant, parts: [.text("")], model: DemoModels.standard)
                let words = (DemoData.messages.last?.text ?? "").split(separator: " ", omittingEmptySubsequences: false)
                for count in 1...max(words.count, 1) where !Task.isCancelled {
                    message.parts = [.text(words.prefix(count).joined(separator: " "))]
                    continuation.yield(.message(message))
                    try? await Task.sleep(for: .milliseconds(24))
                }
                continuation.yield(.finished(.endTurn))
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

public struct DemoText: TextGenerating {
    public init() {}
    public func generate(system: String, prompt: String, images: [ImageAttachment], purpose: ModelPurpose) -> String {
        L("Texto gerado de demonstração.", "Generated demo text.")
    }
    public func streamText(system: String, prompt: String, images: [ImageAttachment], purpose: ModelPurpose) -> AsyncThrowingStream<String, any Error> {
        let text = generate(system: system, prompt: prompt, images: images, purpose: purpose)
        return AsyncThrowingStream { continuation in
            continuation.yield(text)
            continuation.finish()
        }
    }
}

public struct DemoBackend: AgentBackend {
    public let id: BackendID
    public let state: BackendAvailability
    public var runsToolLoop: Bool { id.usesSubscription }
    public init(id: BackendID, state: BackendAvailability) {
        self.id = id
        self.state = state
    }
    public func availability() -> BackendAvailability { state }
    public func models() -> [ModelInfo] { DemoModels.of(id) }
    public func stream(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, any Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(.textDelta("Demo"))
            continuation.yield(.completed(.endTurn))
            continuation.finish()
        }
    }
}

public final class DemoMeetingControl: MeetingControlling {
    private let current: MutexBox<LiveMeeting?>
    private let liveBroadcaster = ChangeBroadcaster<LiveMeeting?>()
    private let mentionBroadcaster = ChangeBroadcaster<MeetingMention>()
    private let detection: DetectedMeeting?
    private let projects: [String: UUID]
    /// - Parameter projects: where the events of the calendar belong, by their id.
    public init(live: LiveMeeting?, detected: DetectedMeeting? = nil, projects: [String: UUID] = ["e1": DemoData.launchProjectID]) {
        current = MutexBox(live)
        detection = detected
        self.projects = projects
    }
    public func live() -> AsyncStream<LiveMeeting?> { liveBroadcaster.stream(startingWith: current.withLock { $0 }) }
    public func mentions() -> AsyncStream<MeetingMention> { mentionBroadcaster.stream() }
    public func detected() -> AsyncStream<DetectedMeeting?> {
        AsyncStream { continuation in continuation.yield(detection) }
    }
    public func suggestedProject(for meeting: DetectedMeeting?, event: CalendarEvent?) -> UUID? { event.flatMap { projects[$0.id] } }
    public func start(_ meeting: DetectedMeeting?, event: CalendarEvent?, project: UUID?) -> UUID {
        var live = DemoData.live
        live.record.meeting.projectID = project
        current.withLock { $0 = live }
        liveBroadcaster.send(live)
        return DemoData.meetingID
    }
    public func setProject(_ id: UUID?) { change { $0.record.meeting.projectID = id } }
    public func link(to event: CalendarEvent?) { change { $0.record.meeting.link(to: event) } }
    public func setLanguage(_ locale: String) -> Bool {
        change { $0.record.meeting.language = locale }
        return true
    }
    private func change(_ body: (inout LiveMeeting) -> Void) {
        let live = current.withLock { live in
            if var changed = live {
                body(&changed)
                live = changed
            }
            return live
        }
        liveBroadcaster.send(live)
    }
    public func stop() {
        current.withLock { $0 = nil }
        liveBroadcaster.send(nil)
    }
    public func takeShot() {}
    public func ask(_ question: String, about meetingID: UUID) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(L("Marina perguntou sobre a taxa de erro aos 23:58.", "Marina asked about the error rate at 23:58."))
            continuation.finish()
        }
    }
    public func summarize(meetingID: UUID) {}
}

public struct DemoCapture: CaptureService {
    public init() {}
    public func windows() -> [CapturableWindow] {
        [CapturableWindow(id: 1, title: L("Revisão de lançamento", "Launch review"), appName: "Zoom", bundleID: "us.zoom.xos", frame: CGRect(x: 0, y: 0, width: 1200, height: 800))]
    }
    public func screenshot(_ target: CaptureTarget, showsCursor: Bool) throws -> Data { Data() }
    public func startRecording(_ target: CaptureTarget, settings: AppSettings.Capture) {}
    public func stopRecording() -> CaptureItem {
        CaptureItem(kind: .recording, fileURL: URL(fileURLWithPath: "/tmp/demo.mov"), pixelWidth: 1920, pixelHeight: 1080, duration: 12)
    }
    public func recordingState() -> AsyncStream<RecordingState> { AsyncStream { $0.yield(.idle) } }
    public func recognizeText(in imageData: Data) -> String { "" }
}

public final class DemoNoteImages: NoteImageStoring {
    private let files = MutexBox<[String: URL]>([:])
    public init() {}
    public func save(_ image: ImageAttachment) throws -> String {
        let path = "Attachments/\(UUID().uuidString).png"
        let url = FileManager.default.temporaryDirectory.appending(path: "nocthly-demo/\(path)")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try image.data.write(to: url)
        files.withLock { $0[path] = url }
        return path
    }
    public func url(for path: String) -> URL? { files.withLock { $0[path] } }
}

/// Says what a file is by its name, and that there is something in it.
public struct DemoFiles: FileReading {
    public init() {}
    public func describe(_ url: URL) throws -> FileAttachment {
        let kind: FileAttachment.Kind = switch url.pathExtension.lowercased() {
        case "": throw FileReadingError.folder
        case "pdf", "doc", "docx", "rtf", "html": .document
        case "xlsx", "csv": .sheet
        case "pptx": .slides
        case "png", "jpg", "jpeg", "heic": .image
        case "mp3", "m4a", "wav": .audio
        case "mp4", "mov": .video
        default: .text
        }
        return FileAttachment(name: url.lastPathComponent, kind: kind, mimeType: kind == .document ? "application/pdf" : "text/plain", byteCount: 184_000)
    }
    public func read(_ url: URL) -> FileContent { FileContent(text: L("Checklist do lançamento", "Launch checklist")) }
}

/// Copies nothing: a file stays where it is, and one nobody added is anywhere.
public final class DemoAttachments: AttachmentsRepository {
    private let files: MutexBox<[UUID: URL]>
    private let contents = MutexBox<[UUID: FileContent]>([:])
    public init(_ files: [UUID: URL] = [:]) { self.files = MutexBox(files) }
    public func add(_ file: FileAttachment, from url: URL) { files.withLock { $0[file.id] = url } }
    public func url(for id: UUID) -> URL? { files.withLock { $0[id] } ?? URL(fileURLWithPath: "/tmp/nocthly-demo/\(id.uuidString)") }
    public func content(of id: UUID) -> FileContent? { contents.withLock { $0[id] } }
    public func save(_ content: FileContent, of id: UUID) { contents.withLock { $0[id] = content } }
    public func delete(id: UUID) { files.withLock { $0[id] = nil }; contents.withLock { $0[id] = nil } }
}

/// A Mac with two drives, one of them not signed in, and without the others.
public struct DemoStorage: StorageLocating {
    public init() {}
    public func locations() -> [StorageLocation] {
        let home = URL.homeDirectory
        func drive(_ id: String, _ name: String, _ folder: String?) -> StorageLocation {
            StorageLocation(
                id: id, name: name, root: folder.map { home.appending(path: "Library/CloudStorage/\($0)", directoryHint: .isDirectory) },
                website: URL(string: "https://example.com/\(id)")
            )
        }
        return [
            StorageLocation(id: StorageLocation.macID, name: L("Este Mac", "This Mac"), root: home.appending(path: "Pictures", directoryHint: .isDirectory)),
            StorageLocation(id: "icloud", name: "iCloud Drive", root: home.appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)),
            drive("google-drive", "Google Drive", "GoogleDrive-ana@example.com/My Drive"), drive("dropbox", "Dropbox", "Dropbox"),
            drive("onedrive", "OneDrive", nil), drive("box", "Box", nil),
        ]
    }
    public func isAvailable(_ folder: URL) -> Bool { !folder.path.contains("Dropbox") }
}

public struct DemoEraser: DataErasing {
    private let isEmpty: Bool
    public init(isEmpty: Bool = false) { self.isEmpty = isEmpty }
    public func count() -> StoredDataCount {
        isEmpty ? StoredDataCount() : StoredDataCount(conversations: 12, meetings: 8, notes: 34, captures: 21, connections: 3, clips: 57, projects: 2, terms: 12, memories: 5, knowledge: 2, skills: 2)
    }
    public func erase(_ scope: DataScope) {}
}

/// Writes nothing.
public struct DemoExporter: DataExporting {
    public init() {}
    public func export(to folder: URL) -> URL { folder.appending(path: "Nocthly", directoryHint: .isDirectory) }
}

public struct DemoUpdates: UpdateChecking {
    public init() {}
    public var currentVersion: String { "0.1.0" }
    public func newerVersion() -> AppUpdate? {
        guard let version = AppVersion("0.2.0"), let page = URL(string: "https://example.com/releases") else { return nil }
        return AppUpdate(version: version, pageURL: page)
    }
}

public final class DemoCalendar: CalendarService {
    private let items: MutexBox<[CalendarEvent]>
    private let list: MutexBox<[CalendarAccount]>
    private let broadcaster = ChangeBroadcaster<Void>()

    public init(_ events: [CalendarEvent], accounts: [CalendarAccount] = []) {
        items = MutexBox(events)
        list = MutexBox(accounts)
    }

    public func events(from start: Date, to end: Date) -> [CalendarEvent] { items.withLock { $0 } }
    public func changes() -> AsyncStream<Void> { broadcaster.stream() }
    public func addReminder(title: String, notes: String?, due: Date?) {}
    public func accounts() -> [CalendarAccount] { list.withLock { $0 } }
    public func hasOwnAccounts() -> Bool { accounts().contains { $0.route != .mac } }

    public func reply(_ reply: EventReply, to event: CalendarEvent) {
        items.withLock { items in for index in items.indices where items[index].id == event.id { items[index].reply = reply } }
        broadcaster.send(())
    }

    public func create(_ draft: CalendarDraft, in place: String?) -> CalendarEvent {
        let event = CalendarEvent(
            id: UUID().uuidString, title: draft.title, start: draft.start, end: draft.end, isAllDay: draft.isAllDay, attendees: draft.guests, location: draft.location
        )
        items.withLock { $0.append(event) }
        broadcaster.send(())
        return event
    }

    func change(_ change: (inout [CalendarAccount]) -> Void) {
        list.withLock(change)
        broadcaster.send(())
    }
}

/// Signs in to an account that nobody has, after a moment.
struct DemoCalendarSignIn: CalendarConnecting {
    let calendar: DemoCalendar
    init(_ calendar: DemoCalendar) { self.calendar = calendar }

    var routes: [CalendarAccount.Route] { [.google, .outlook] }

    func signIn(_ route: CalendarAccount.Route, again accountID: String?) async throws -> String {
        try await Task.sleep(for: .seconds(1.6))
        let id = accountID ?? UUID().uuidString
        calendar.change { accounts in
            if let index = accounts.firstIndex(where: { $0.id == id }) { return accounts[index].problem = nil }
            accounts.append(CalendarAccount(
                id: id, route: route, serviceID: route == .google ? "google-calendar" : "outlook", name: "luiza.prado@example.com",
                calendars: [.init(id: "\(id)/1", name: L("Pessoal", "Personal"), colorHex: "#33B679")]
            ))
        }
        return id
    }

    func approvalPage(for route: CalendarAccount.Route) -> URL? { route == .outlook ? URL(string: "https://example.com/approve") : nil }
    func remove(_ accountID: String) { calendar.change { $0.removeAll { $0.id == accountID } } }
    func removeAll() { calendar.change { $0.removeAll { $0.route != .mac } } }
}

/// Hears what it was given, and goes on until the person has enough.
public final class DemoDictation: DictationService {
    private let updates: [DictationUpdate]?
    private let error: DictationProblem?
    private let current = MutexBox<AsyncThrowingStream<DictationUpdate, any Error>.Continuation?>(nil)

    public init(_ updates: [DictationUpdate]? = nil, error: DictationProblem? = nil) {
        self.updates = updates
        self.error = error
    }

    public func listen(locale: String?, vocabulary: [String]) -> AsyncThrowingStream<DictationUpdate, any Error> {
        let (stream, continuation) = AsyncThrowingStream<DictationUpdate, any Error>.makeStream()
        for update in updates ?? Self.sample { continuation.yield(update) }
        if let error { continuation.finish(throwing: error) }
        current.withLock { $0 = continuation }
        return stream
    }

    public func finish() async { current.withLock { $0 }?.finish() }

    private static var sample: [DictationUpdate] {
        [
            .listening, .level(0.8),
            .text(
                settled: L("Resuma a reunião de ontem", "Summarize yesterday's meeting"),
                volatile: L("e diga o que ficou para a Marina", "and tell me what is left for Marina")
            ),
        ]
    }
}

public struct DemoTranscriptionKeys: TranscriptionKeyTesting {
    public init() {}
    public func test(_ key: String, for engine: TranscriptionEngineID) async throws {}
}

public struct DemoPermissions: PermissionsService {
    public init() {}
    public func status(of kind: PermissionKind) -> PermissionStatus {
        switch kind {
        case .microphone, .calendar: .granted
        case .screenRecording: .denied
        case .systemAudio, .reminders: .notDetermined
        }
    }
    public func request(_ kind: PermissionKind) -> PermissionStatus { .granted }
    public func openSettings(for kind: PermissionKind) {}
}

@MainActor
public final class DemoSystem: SystemActions {
    public init() {}
    public func open(_ url: URL) {}
    public func copyToClipboard(_ text: String) {}
    public func copyImageToClipboard(_ png: Data) {}
    public func pickFolder(prompt: String) async -> URL? { nil }
    public func pickImage() async -> URL? { nil }
    public func revealInFinder(_ url: URL) {}
    public func beginScreenshot() {}
    public func beginRecording() {}
    public func setLaunchAtLogin(_ enabled: Bool) throws {}
    public func runStealthProbe() async -> StealthStatus { .hidden }
    public var stealthStatus: StealthStatus { .hidden }
    public func quit() {}
}
