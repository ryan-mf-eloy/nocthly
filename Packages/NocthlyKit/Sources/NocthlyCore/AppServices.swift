import Foundation

/// Everything the screens can use. Built once by the app, or by the demo module for previews and tests.
public struct AppServices: Sendable {
    public var notes: any NotesRepository
    public var conversations: any ConversationsRepository
    public var meetings: any MeetingsRepository
    public var captures: any CapturesRepository
    public var projects: any ProjectsRepository
    /// The projects and the one in use, for the screens.
    public var projectDesk: ProjectDesk
    public var clips: any ClipsRepository
    public var clipboard: any ClipboardService
    public var media: any MediaService
    public var connections: any ConnectionManaging
    public var assistant: any AssistantService
    public var text: any TextGenerating
    public var backends: [any AgentBackend]
    public var meetingControl: any MeetingControlling
    public var capture: any CaptureService
    public var calendar: any CalendarService
    /// Asks for permissions, one at a time, and knows how each request is going.
    public var permissionCenter: PermissionCenter
    public var secrets: any SecretStore
    /// Opens the secrets when the Mac wants to ask the person first. `nil` where they are never closed.
    public var secretsDesk: SecretsDesk?
    public var approvals: any ApprovalQueueing
    public var system: any SystemActions
    public var noteImages: any NoteImageStoring
    public var storage: any StorageLocating
    public var eraser: any DataErasing
    public var updates: any UpdateChecking
    public var handoff: AssistantHandoff
    /// Takes the files along when the general folder changes. `nil` where there are no files, as in the demo.
    public var storageMover: (any StorageMoving)?
    /// Writes everything out for the person to take away. `nil` where there is nothing to write.
    public var exporter: (any DataExporting)?
    // What these are for is not on screen where they are `nil`.
    public var files: (any FileReading)?
    public var attachments: (any AttachmentsRepository)?
    public var dictation: (any DictationService)?
    /// Tries the keys of the services that transcribe meetings.
    public var transcriptionKeys: (any TranscriptionKeyTesting)?
    public var glossary: (any GlossaryRepository)?
    public var memories: (any MemoryRepository)?
    public var knowledge: (any KnowledgeService)?
    public var linkPreviews: (any LinkPreviewing)?
    public var widgetActions: (any WidgetActing)?
    public var calendarDesk: CalendarDesk?
    /// What the person taught the assistant to do.
    public var skills: (any SkillsService)?
    /// The vaults of Obsidian on this Mac.
    public var vaults: (any VaultFinding)?

    public init(
        notes: any NotesRepository, conversations: any ConversationsRepository, meetings: any MeetingsRepository,
        captures: any CapturesRepository, projects: any ProjectsRepository, clips: any ClipsRepository,
        clipboard: any ClipboardService, media: any MediaService, connections: any ConnectionManaging, assistant: any AssistantService,
        text: any TextGenerating, backends: [any AgentBackend], meetingControl: any MeetingControlling,
        capture: any CaptureService, calendar: any CalendarService, permissions: any PermissionsService,
        secrets: any SecretStore, approvals: any ApprovalQueueing, system: any SystemActions,
        noteImages: any NoteImageStoring, storage: any StorageLocating, eraser: any DataErasing, updates: any UpdateChecking, handoff: AssistantHandoff
    ) {
        self.notes = notes
        self.conversations = conversations
        self.meetings = meetings
        self.captures = captures
        self.projects = projects
        projectDesk = ProjectDesk(projects)
        self.clips = clips
        self.clipboard = clipboard
        self.media = media
        self.connections = connections
        self.assistant = assistant
        self.text = text
        self.backends = backends
        self.meetingControl = meetingControl
        self.capture = capture
        self.calendar = calendar
        permissionCenter = PermissionCenter(permissions)
        self.secrets = secrets
        self.approvals = approvals
        self.system = system
        self.noteImages = noteImages
        self.storage = storage
        self.eraser = eraser
        self.updates = updates
        self.handoff = handoff
    }

    /// The permissions for whoever only wants to read or ask one. Requests go through `permissionCenter` too.
    public var permissions: any PermissionsService {
        get { GuidedPermissions(center: permissionCenter) }
        set { permissionCenter = PermissionCenter(newValue) }
    }

    /// What there is of an agenda to show. An account that was signed in to here needs nothing from the Mac.
    public func calendarAccess() async -> PermissionStatus {
        let status = await permissionCenter.service.status(of: .calendar)
        if status != .granted, await calendar.hasOwnAccounts() { return .granted }
        return status
    }
}

/// Pending approvals, shared between the agent runtime that waits and the UI that answers.
public protocol ApprovalQueueing: ApprovalRequesting {
    /// Current value first, then every change.
    func pending() -> AsyncStream<[ApprovalRequest]>
    func resolve(id: UUID, with decision: ApprovalDecision)
}

public enum StealthStatus: Hashable, Sendable {
    case hidden
    /// This macOS shows Nocthly in at least one capture method.
    case notGuaranteed
    case inconclusive(reason: String)
    case off
}

/// Things only the app shell can do.
@MainActor
public protocol SystemActions: Sendable {
    func open(_ url: URL)
    func copyToClipboard(_ text: String)
    func copyImageToClipboard(_ png: Data)
    /// Shows the system file picker. `nil` when cancelled.
    func pickFolder(prompt: String) async -> URL?
    func pickImage() async -> URL?
    /// - Parameter kinds: file extensions, such as "json".
    func pickFile(kinds: [String]) async -> URL?
    /// Several files of any kind. Empty when cancelled.
    func pickFiles() async -> [URL]
    func revealInFinder(_ url: URL)
    /// Starts the interactive screenshot flow.
    func beginScreenshot()
    /// The same for a recording. While one runs, ends it and keeps it.
    func beginRecording()
    func setLaunchAtLogin(_ enabled: Bool) throws
    /// What macOS says, since the person can also change it in System Settings. `nil` when nobody can tell.
    var launchesAtLogin: Bool? { get }
    func runStealthProbe() async -> StealthStatus
    var stealthStatus: StealthStatus { get }
    func quit()
    /// Quits and comes back, e.g. for a permission that macOS only gives to a new copy.
    func reopen()
}

extension SystemActions {
    public var launchesAtLogin: Bool? { nil }
    public func pickFile(kinds: [String]) async -> URL? { nil }
    public func pickFiles() async -> [URL] { [] }
    public func reopen() { quit() }
}

/// Default queue used by the app.
public final class ApprovalQueue: ApprovalQueueing {
    private struct Waiting {
        var request: ApprovalRequest
        var continuation: CheckedContinuation<ApprovalDecision, Never>
    }

    private let waiting = MutexBox<[Waiting]>([])
    private let broadcaster = ChangeBroadcaster<[ApprovalRequest]>()
    private let timeout: Duration

    public init(timeout: Duration = .seconds(600)) { self.timeout = timeout }

    public func pending() -> AsyncStream<[ApprovalRequest]> {
        broadcaster.stream(startingWith: waiting.withLock { $0.map(\.request) })
    }

    /// Denies on timeout and when the waiting task is cancelled.
    public func decide(_ request: ApprovalRequest) async -> ApprovalDecision {
        let expiry = Task { [timeout, weak self] in
            try? await Task.sleep(for: timeout)
            if !Task.isCancelled { self?.resolve(id: request.id, with: .deny) }
        }
        defer { expiry.cancel() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: .deny)
                    return
                }
                waiting.withLock { $0.append(Waiting(request: request, continuation: continuation)) }
                publish()
                // Cancellation may have fired between the check and the append.
                if Task.isCancelled { resolve(id: request.id, with: .deny) }
            }
        } onCancel: {
            resolve(id: request.id, with: .deny)
        }
    }

    public func resolve(id: UUID, with decision: ApprovalDecision) {
        let removed = waiting.withLock { list -> [Waiting] in
            let match = list.filter { $0.request.id == id }
            list.removeAll { $0.request.id == id }
            return match
        }
        guard !removed.isEmpty else { return }
        for item in removed { item.continuation.resume(returning: decision) }
        publish()
    }

    private func publish() { broadcaster.send(waiting.withLock { $0.map(\.request) }) }
}
