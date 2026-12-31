import AppKit
import Network
import NocthlyAgents
import NocthlyAudio
import NocthlyCapture
import NocthlyCore
import NocthlyMCP
import NocthlyMeetings
import NocthlyStore
import NocthlySystem

/// The real services, wired together. The only place that knows every module.
@MainActor
final class LiveServices {
    let services: AppServices
    /// For the results of conversations that are opened again.
    let widget: AgentRuntime.WidgetBuilder
    let capture: ScreenCaptureService
    /// What the person should know about the services themselves.
    let notices: AsyncStream<Peek>

    private let database: NocthlyDatabase
    private let mirror: NotesMirror
    private let connections: ConnectionManager
    private let meetings: MeetingController
    private let programs: CLIRuntime
    private let bridge: BridgeListener
    private let settings: SettingsStore
    private let network = NWPathMonitor()
    private var isOnline = true
    private var settingsTask: Task<Void, Never>?

    /// `~/Library/Application Support/Nocthly`
    static var folder: URL { URL.applicationSupportDirectory.appending(path: "Nocthly", directoryHint: .isDirectory) }

    init(
        settings: SettingsStore, system: any SystemActions,
        confirmCertificate: @escaping @Sendable (LocalCertificateRequest) async -> Bool,
        currentDisplay: @escaping @Sendable () async -> UInt32?
    ) throws {
        let folder = Self.folder
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let (notices, notify) = AsyncStream.makeStream(of: Peek.self)
        let (database, storageNotice) = try Self.openDatabase(in: folder)
        if let storageNotice { notify.yield(storageNotice) }
        // The tools of a connection used to be in this list, by name alone: another one could take the name.
        settings.settings.ai.alwaysAllowedTools.removeAll { !NativeTools.names.contains($0) }

        let notes = NoteStore(database: database), conversations = ConversationStore(database: database)
        let meetingStore = MeetingStore(database: database)
        let secrets = KeychainSecretStore(), calendar = AppleCalendar(), approvals = ApprovalQueue()
        let attachments = NoteAttachments(database: database)
        let mirror = NotesMirror(database: database, folder: settings.settings.notes.mirrorFolder)
        let capture = ScreenCaptureService()
        let systemAudio = SystemAudioPermission()

        // Tools. The meeting controller comes later, and the tools only ask for it when they run.
        let controller = MutexBox<MeetingController?>(nil)
        let native = NativeTools(
            notes: notes, meetings: meetingStore, calendar: calendar, capture: capture,
            liveMeeting: {
                guard let controller = controller.withLock({ $0 }) else { return nil }
                return await NativeTools.currentMeeting(of: controller)
            },
            displayID: currentDisplay
        )
        let connections = ConnectionManager(
            repository: ConnectionStore(database: database), secrets: secrets, approvals: approvals,
            reservedToolNames: NativeTools.names, clientVersion: version, confirmCertificate: confirmCertificate,
            openURL: { url in await system.open(url) }
        )
        let hub = ToolHub(native: native, connections: connections, approvals: approvals, store: settings)

        // Models.
        let transport = URLSessionHTTPTransport()
        let programs = CLIRuntime(folder: folder.appending(path: "cli", directoryHint: .isDirectory))
        let bridge = BridgeListener(
            socketURL: BridgeListener.defaultSocketURL(in: folder),
            onFailure: { error in
                notify.yield(Peek(
                    symbol: "wrench.and.screwdriver", title: L("Respondendo sem ferramentas", "Answering without tools"),
                    message: L("Os apps de linha de comando não alcançam suas notas e conexões agora. \(error.localizedDescription)",
                               "The command-line apps cannot reach your notes and connections now. \(error.localizedDescription)"),
                    duration: 12
                ))
            },
            handler: { connection in Task { await Self.serve(hub, to: connection, version: version) } }
        )
        let provider: BridgeCommandProvider = { _ in
            guard let program = Bundle.main.url(forAuxiliaryExecutable: "nocthly-bridge") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return bridge.command(bridge: program, session: UUID().uuidString)
        }
        let backends: [any AgentBackend] = [
            AnthropicBackend(secrets: secrets, transport: transport),
            OpenAIBackend(secrets: secrets, transport: transport),
            GeminiBackend(secrets: secrets, transport: transport),
            ClaudeCLIBackend(runtime: programs, bridge: provider),
            CodexBackend(runtime: programs, bridge: provider),
            AntigravityBackend(runtime: programs, bridge: provider),
            AppleOnDeviceBackend(),
        ]
        let router = ModelRouter(backends: backends, settings: settings.reader)
        let text = TextGenerator(router: router)
        let widget: AgentRuntime.WidgetBuilder = { call, tool, result in
            guard let tool else { return nil }
            return connections.widget(for: call, tool: tool, result: result)
        }
        let assistant = AgentRuntime(
            conversations: conversations, router: router, tools: hub, bridge: bridge, settings: settings.reader, widget: widget
        )

        // Answers for the meeting are turns like any other, but they are not part of the history.
        let aside = ConversationStore(database: try NocthlyDatabase.inMemory())
        let meetingAssistant = AgentRuntime(
            conversations: aside, router: router, tools: hub, bridge: bridge, settings: settings.reader, widget: widget
        )
        let meetings = MeetingController(
            transcriber: MeetingTranscriber(systemAudio: systemAudio), detector: MeetingDetector(), meetings: meetingStore, notes: notes,
            text: text, capture: capture, screenTools: .system, calendar: calendar, settings: settings.reader
        ) { request, onPartial in
            try await MeetingAnswering.answer(request, with: meetingAssistant, in: aside, onPartial: onPartial)
        }
        controller.withLock { $0 = meetings }

        services = AppServices(
            notes: notes, conversations: conversations, meetings: meetingStore, captures: CaptureStore(database: database),
            connections: connections, assistant: assistant, text: text, backends: backends, meetingControl: meetings,
            capture: capture, calendar: calendar, permissions: SystemPermissions(systemAudio: systemAudio), secrets: secrets, approvals: approvals,
            system: system, noteImages: attachments, storage: SystemStorage(),
            eraser: DataEraser(database: database, mirror: mirror, connections: connections),
            updates: GitHubUpdates(repository: "ryan-mf-eloy/nocthly", currentVersion: version),
            handoff: AssistantHandoff()
        )
        self.settings = settings
        self.widget = widget
        self.notices = notices
        self.database = database
        self.mirror = mirror
        self.capture = capture
        self.connections = connections
        self.meetings = meetings
        self.programs = programs
        self.bridge = bridge
    }

    /// The app opens even when the disk or the file does not let it save. It says so instead of losing things quietly.
    private static func openDatabase(in folder: URL) throws -> (NocthlyDatabase, Peek?) {
        func notice(_ title: String, _ message: String) -> Peek {
            Peek(symbol: "externaldrive.badge.exclamationmark", title: title, message: message, duration: nil)
        }
        do {
            let (database, damaged) = try NocthlyDatabase.openReplacingDamaged(folder: folder)
            guard let damaged else { return (database, nil) }
            return (database, notice(
                L("Comecei um arquivo de dados novo", "I started a new data file"),
                L("O antigo estava danificado. Ele continua guardado como \(damaged.lastPathComponent).",
                  "The old one was damaged. It is still there, as \(damaged.lastPathComponent).")
            ))
        } catch {
            return (try NocthlyDatabase.inMemory(), notice(
                L("Nada está sendo salvo", "Nothing is being saved"),
                L("Não consegui abrir seus dados. O que você fizer agora se perde ao encerrar. \(error.localizedDescription)",
                  "Your data could not be opened. What you do now is lost when you quit. \(error.localizedDescription)")
            ))
        }
    }

    // MARK: Life cycle

    /// Everything here may take a while and none of it delays the notch.
    func start() {
        // It tries again before each answer that needs it, and only then is a failure worth telling.
        try? bridge.start()
        Task { [connections] in try? await connections.start() }
        Task { [mirror] in await mirror.start() }
        Task { [meetings] in await meetings.recover() }
        Task(priority: .background) { [database] in
            try? await Task.sleep(for: .seconds(20))
            _ = try? await database.removeOrphanedFiles()
        }
        network.pathUpdateHandler = { [weak self] path in
            let isOnline = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(isOnline: isOnline) }
        }
        network.start(queue: DispatchQueue(label: "app.nocthly.network"))
        settingsTask = Task { [mirror, meetings, updates = settings.updates()] in
            var last: (folder: URL?, noticesCalls: Bool)?
            for await settings in updates {
                if last?.folder != settings.notes.mirrorFolder || last == nil { await mirror.setFolder(settings.notes.mirrorFolder) }
                if last?.noticesCalls != settings.noticesCalls { await meetings.updateDetection() }
                last = (settings.notes.mirrorFolder, settings.noticesCalls)
            }
        }
    }

    private func networkChanged(isOnline: Bool) {
        defer { self.isOnline = isOnline }
        if isOnline, !self.isOnline { reconnect() }
    }

    /// After sleep or when the network returns.
    func reconnect() { Task { [connections] in await connections.retryFailed() } }

    /// The mirror only watches recent files. Opening the notes is the moment to look at all of them.
    func syncNotes() { Task { [mirror] in _ = try? await mirror.sync() } }

    /// Saves what is open. The caller limits how long it waits.
    func shutdown() async {
        settingsTask?.cancel()
        network.cancel()
        await withTaskGroup(of: Void.self) { [meetings, programs, connections, mirror, capture] group in
            group.addTask { await meetings.shutdown() }
            group.addTask { await programs.terminateAll() }
            group.addTask { await connections.stop() }
            group.addTask { await mirror.stop() }
            group.addTask {
                for await state in capture.recordingState() {
                    if case .recording = state { _ = try? await capture.stopRecording() }
                    return
                }
            }
        }
        bridge.stop()
    }

    private nonisolated static func serve(_ hub: ToolHub, to connection: BridgeConnection, version: String) async {
        defer { connection.close() }
        let server = NocthlyMCPServer(version: version, list: { await hub.tools() }, call: { try await hub.call($0) })
        try? await server.serve(input: connection.readDescriptor, output: connection.writeDescriptor)
    }
}
