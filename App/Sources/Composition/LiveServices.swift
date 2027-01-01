import AppKit
import Network
import NocthlyAgents
import NocthlyAudio
import NocthlyCapture
import NocthlyClipboard
import NocthlyCore
import NocthlyFiles
import NocthlyMCP
import NocthlyMedia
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
    private let exporter: MeetingExporter
    private let storage: SystemStorage
    private let connections: ConnectionManager
    private let assistant: AgentRuntime
    private let meetings: MeetingController
    private let clipboard: ClipboardWatcher
    private let media: NowPlayingService
    private let programs: CLIRuntime
    private let bridge: BridgeListener
    private let settings: SettingsStore
    private let network = NWPathMonitor()
    private var isOnline = true
    private var secretsTask: Task<Void, Never>?
    private var settingsTask: Task<Void, Never>?
    private var foldersTask: Task<Void, Never>?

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
        let projects = ProjectStore(database: database)
        let meetingStore = MeetingStore(database: database)
        let secrets = SecretVault(KeychainDrawer()), approvals = ApprovalQueue()
        let attachments = NoteAttachments(database: database)
        let files = FileReader(speech: FileTranscriber(settings: settings.reader)), conversationFiles = AttachmentStore(database: database)
        let glossary = GlossaryStore(database: database), memories = MemoryStore(database: database)
        let knowledge = KnowledgeStore(database: database, files: files)
        let systemAudio = SystemAudioPermission(), permissions = SystemPermissions(systemAudio: systemAudio)
        let permissionCenter = PermissionCenter(permissions)

        // What is also kept as files in the person's own folder. `useFolders` says where the mirror writes.
        let reader = settings.reader
        let storage = SystemStorage { reader().storage.folder }
        let mirror = NotesMirror(database: database)
        let exporter = MeetingExporter(database: database, settings: reader)
        let capture = ScreenCaptureService(files: CaptureFiles(
            root: { reader().storageFolder },
            onFallback: {
                notify.yield(Peek(
                    symbol: "externaldrive.badge.exclamationmark", title: L("Usando este Mac", "Using this Mac"),
                    message: L("A pasta escolhida não está disponível agora.", "The folder you chose is not available right now.")
                ))
            }
        ))

        let connections = ConnectionManager(
            repository: ConnectionStore(database: database), secrets: secrets, approvals: approvals,
            reservedToolNames: NativeTools.names, clientVersion: version,
            registration: ServiceRegistration(info: Bundle.main.infoDictionary ?? [:]), confirmCertificate: confirmCertificate,
            openURL: { url in await system.open(url) }
        )

        // The accounts of the Mac and the ones that were signed in to here, as one calendar.
        let appleCalendar = AppleCalendar { await permissionCenter.ask(.reminders) }
        let ownCalendars = OwnCalendars(
            registration: CalendarRegistration(info: Bundle.main.infoDictionary ?? [:]), connections: connections,
            repository: CalendarAccountStore(database: database), secrets: secrets, openURL: { url in await system.open(url) },
            added: { reader().calendars.added[$0] ?? [] }
        )
        let calendar = CalendarHub(
            mac: appleCalendar, own: [ownCalendars], hidden: { Set(reader().calendars.hidden) },
            remind: { title, notes, due in try await appleCalendar.addReminder(title: title, notes: notes, due: due) }
        )

        let skillsFolder = folder.appending(path: "Skills", directoryHint: .isDirectory)
        let skills = SkillLibrary(folder: skillsFolder) { reader().assistant.skills }

        // Tools. The meeting controller comes later, and the tools only ask for it when they run.
        let controller = MutexBox<MeetingController?>(nil)
        let native = NativeTools(
            notes: notes, meetings: meetingStore, calendar: calendar, capture: capture,
            liveMeeting: {
                guard let controller = controller.withLock({ $0 }) else { return nil }
                return await NativeTools.currentMeeting(of: controller)
            },
            eventProjects: { events in await controller.withLock { $0 }?.suggestedProjects(for: events) },
            displayID: currentDisplay, knowledge: knowledge, memories: memories, skills: skills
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
        let personal = PersonalSources(glossary: glossary, memories: memories, knowledge: knowledge, skills: skills)
        let assistant = AgentRuntime(
            conversations: conversations, projects: projects, router: router, tools: hub, bridge: bridge, files: files, attachments: conversationFiles,
            personal: personal, settings: settings.reader, widget: widget,
            deeds: { conversation in (try? await conversations.deeds(in: conversation)) ?? [] }
        )

        // Answers for the meeting are turns like any other, but they are not part of the history.
        let aside = ConversationStore(database: try NocthlyDatabase.inMemory())
        let meetingAssistant = AgentRuntime(
            conversations: aside, projects: projects, router: router, tools: hub, bridge: bridge, personal: personal,
            settings: settings.reader, widget: widget
        )
        let transcriber = MeetingTranscriber(systemAudio: systemAudio, secrets: secrets)
        let meetings = MeetingController(
            transcriber: transcriber, detector: MeetingDetector(), meetings: meetingStore, notes: notes,
            projects: projects, text: text, capture: capture, screenTools: .system(watching: capture) { await permissions.status(of: .screenRecording) == .granted },
            calendar: calendar, glossary: glossary, settings: settings.reader
        ) { request, onPartial in
            try await MeetingAnswering.answer(request, with: meetingAssistant, in: aside, onPartial: onPartial)
        }
        controller.withLock { $0 = meetings }

        let clips = ClipStore(database: database)
        let clipboard = ClipboardWatcher(clips: clips, settings: settings)
        let media = NowPlayingService(
            adapter: .inside(.main), settings: settings.reader, usesOnlyOfficialWays: { $0.player.usesOnlyOfficialWays }, updates: { settings.updates() }
        )

        var services = AppServices(
            notes: notes, conversations: conversations, meetings: meetingStore, captures: CaptureStore(database: database),
            projects: projects, clips: clips, clipboard: clipboard, media: media,
            connections: connections, assistant: assistant, text: text, backends: backends, meetingControl: meetings,
            capture: capture, calendar: calendar, permissions: permissions, secrets: secrets, approvals: approvals,
            system: system, noteImages: attachments, storage: storage,
            eraser: DataEraser(
                database: database, mirror: mirror, exporter: exporter, connections: connections, calendars: ownCalendars, skills: skillsFolder,
                forgetRecordings: { try capture.forgetRecordings() }
            ),
            updates: GitHubUpdates(repository: "ryan-mf-eloy/nocthly", currentVersion: version),
            handoff: AssistantHandoff()
        )
        services.linkPreviews = LinkPreviewer(previews: clips, settings: settings)
        services.permissionCenter = permissionCenter
        services.secretsDesk = SecretsDesk(secrets)
        services.files = files
        services.attachments = conversationFiles
        services.widgetActions = WidgetActions(
            tools: hub, connections: connections, conversations: conversations, projects: projects, deeds: conversations,
            complete: { try connections.completed($0, with: $1) }, read: { try connections.outcome(of: $0, $1) }
        )
        services.calendarDesk = CalendarDesk(calendar, own: ownCalendars, permissions: permissions)
        services.vaults = ObsidianVaults()
        services.glossary = glossary
        services.memories = memories
        services.knowledge = knowledge
        services.skills = skills
        services.exporter = DataExporter(database: database, skills: skillsFolder, settings: reader)
        services.storageMover = StorageMover(database: database, exporter: exporter, mirror: mirror, settings: reader)
        services.dictation = VoiceDictation(language: { reader().spokenLanguage }, calls: { meetings.detected() })
        services.transcriptionKeys = transcriber
        self.services = services
        self.settings = settings
        self.widget = widget
        self.notices = notices
        self.database = database
        self.mirror = mirror
        self.exporter = exporter
        self.storage = storage
        self.capture = capture
        self.connections = connections
        self.assistant = assistant
        self.meetings = meetings
        self.clipboard = clipboard
        self.media = media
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
        let desk = services.secretsDesk
        desk?.onOpen = { [weak self] in
            self?.reconnect()
            Task { await self?.services.calendar.refresh() }
        }
        secretsTask = Task { await desk?.follow() }
        // It tries again before each answer that needs it, and only then is a failure worth telling.
        try? bridge.start()
        Task { [connections] in try? await connections.start() }
        followFolders()
        Task { [mirror, exporter, foldersTask] in
            await foldersTask?.value
            await mirror.start()
            await exporter.start()
        }
        Task { [meetings] in await meetings.recover() }
        clipboard.start()
        Task { [media] in await media.start() }
        Task(priority: .background) { [database] in
            try? await Task.sleep(for: .seconds(20))
            _ = try? await database.removeOrphanedFiles()
        }
        network.pathUpdateHandler = { [weak self] path in
            let isOnline = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(isOnline: isOnline) }
        }
        network.start(queue: DispatchQueue(label: "app.nocthly.network"))
        settingsTask = Task { [weak self, meetings, exporter, first = settings.settings, updates = settings.updates()] in
            var last = first
            for await settings in updates {
                if last.storage != settings.storage || last.notes.mirrorFolder != settings.notes.mirrorFolder { self?.followFolders() }
                if last.noticesCalls != settings.noticesCalls { await meetings.updateDetection() }
                // Erases the ones that are already older.
                if last.meetings.keepsDays != settings.meetings.keepsDays { await exporter.wake() }
                last = settings
            }
        }
    }

    /// One at a time, so that the last choice is the one that stays.
    private func followFolders() {
        foldersTask = Task { [weak self, previous = foldersTask] in
            await previous?.value
            await self?.useFolders()
        }
    }

    /// Finds out where the person's files go. A drive may take long or be gone, so nothing here holds the main thread.
    private func useFolders() async {
        if let chosen = settings.settings.storage.folder {
            let real = await storage.settled(chosen)
            // Coming back here is right: the settings changed.
            if real != chosen, settings.settings.storage.folder == chosen { settings.settings.storage.folder = real }
        }
        let now = settings.settings
        if now.notes.mirrorFolder == nil, now.storage.keepsNotes {
            let general = now.storageFolder
            let ready = try? await FolderAccess.run(in: general, within: FolderAccess.questionLimit) {
                let folder = StorageArea.notes.folder(in: general)
                try FolderAccess.prepare(folder)
                return folder
            }
            // Not there now. The mirror says so, and tries again with each note.
            await mirror.setFolder(ready ?? StorageArea.notes.folder(in: general) { _ in false })
        } else {
            await mirror.setFolder(now.notes.mirrorFolder)
        }
        await exporter.wake()
    }

    private func networkChanged(isOnline: Bool) {
        defer { self.isOnline = isOnline }
        if isOnline, !self.isOnline { reconnect() }
    }

    /// After sleep or when the network returns.
    func reconnect() {
        Task { [connections] in await connections.retryFailed() }
        // So do drives.
        followFolders()
    }

    /// The mirror only watches recent files. Opening the notes is the moment to look at all of them.
    func syncNotes() { Task { [mirror] in _ = try? await mirror.sync() } }

    /// Saves what is open. The caller limits how long it waits.
    func shutdown() async {
        settingsTask?.cancel()
        secretsTask?.cancel()
        network.cancel()
        clipboard.stop()
        await withTaskGroup(of: Void.self) { [assistant, meetings, media, programs, connections, mirror, exporter, capture] group in
            group.addTask { await assistant.shutdown() }
            group.addTask { await meetings.shutdown() }
            group.addTask { await media.stop() }
            group.addTask { await programs.terminateAll() }
            group.addTask { await connections.stop() }
            group.addTask { await mirror.stop() }
            group.addTask { await exporter.stop() }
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
