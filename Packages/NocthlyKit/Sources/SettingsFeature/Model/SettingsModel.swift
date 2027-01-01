import Foundation
import NocthlyCore
import NocthlyDesign
import NocthlyShortcuts
import Observation

/// What the settings sections share. Lives as long as the screen; does nothing until a section loads its part.
@Observable
final class SettingsModel {
    enum FolderTarget { case general, captures, notes, export, knowledge, document, skill, skillFile }
    /// What takes the whole screen of the settings.
    enum Page: Hashable { case sections, licences }

    let services: AppServices
    let settings: SettingsStore
    let notch: NotchModel
    let hotkeys: HotkeyStore
    let providers: ProvidersModel
    let permissions: PermissionCenter
    let stealth: StealthModel
    let erasure: ErasureModel
    let updates: UpdatesModel
    let calls: CallWatch
    let storage: StorageModel
    let clipboard: ClipboardOptions
    let transcription: TranscriptionModel
    let personal: PersonalModel

    private(set) var page = Page.sections
    /// The parts that were opened. They stay so while the settings are on screen.
    var unfolded: Set<SettingsFold> = []

    /// Where the licences are read from. The scenes have no app around them, so they bring their own.
    @ObservationIgnored var licencesFile = Licences.file
    /// Freezes the recorder of the main shortcut, for the scenes.
    @ObservationIgnored var recorderPreview: NShortcutRecorder.Preview?

    /// The kind of work whose model is being chosen.
    var choosing: ModelPurpose?

    /// What is being searched for.
    var query = "" {
        didSet { if query != oldValue { picked = 0 } }
    }
    private(set) var picked = 0
    /// Where search has just led to. It is lit for a moment.
    private(set) var sought: SettingID?
    @ObservationIgnored private var seeking: Task<Void, Never>?
    /// The scenes keep it lit.
    @ObservationIgnored var lightingTime = Duration.seconds(1.6)

    var toast: NToastItem?
    /// Everything is being written out.
    private(set) var isExporting = false
    /// Fewer days were chosen for the meetings, and some of them would go at once.
    var shortening: MeetingShortening?
    private(set) var loginProblem: String?
    private var isLoginItem: Bool?
    /// A folder is about to be chosen during a call, where the system's picker would be seen.
    var folderWaiting: FolderTarget?
    private var connections: [ConnectionState] = []

    /// - Parameter mover: takes the files along when the general folder changes. Without it nothing is offered.
    init(
        services: AppServices, notch: NotchModel, settings: SettingsStore, hotkeys: HotkeyStore = .shared, mover: StorageMover? = nil
    ) {
        self.services = services
        self.settings = settings
        self.notch = notch
        self.hotkeys = hotkeys
        providers = ProvidersModel(backends: services.backends, secrets: services.secrets, settings: settings)
        permissions = services.permissionCenter
        stealth = StealthModel(system: services.system, settings: settings)
        erasure = ErasureModel(eraser: services.eraser)
        updates = UpdatesModel(checker: services.updates)
        calls = CallWatch(control: services.meetingControl)
        storage = StorageModel(storage: services.storage, settings: settings, mover: mover)
        clipboard = ClipboardOptions(services: services, settings: settings)
        transcription = TranscriptionModel(secrets: services.secrets, tester: services.transcriptionKeys, settings: settings)
        personal = PersonalModel(services: services)
        personal.say = { [weak self] in self?.toast = $0 }
    }

    // MARK: - Going around

    func open(_ section: SettingsSection) {
        page = .sections
        query = ""
        notch.send(.open(.settings(section)))
    }

    func show(_ page: Page) { self.page = page }

    /// - Parameter step: -1 for the section above, 1 for the one below.
    func move(_ step: Int, from section: SettingsSection) {
        let all = SettingsSection.allCases
        guard let index = all.firstIndex(of: section), all.indices.contains(index + step) else { return }
        open(all[index + step])
    }

    // MARK: - Searching

    var isSearching: Bool { !query.allSatisfy(\.isWhitespace) }
    /// As many as fit, so there is nothing to scroll. Another letter brings the rest.
    var found: [SettingID] { Array(SettingsSearch.results(for: query).prefix(9)) }

    func pick(_ step: Int) { picked = min(max(picked + step, 0), max(found.count - 1, 0)) }

    func openPicked() {
        let found = found
        if found.indices.contains(picked) { seek(found[picked]) }
    }

    /// Goes to a setting and shows which one it is.
    func seek(_ id: SettingID) {
        if let fold = id.fold { unfolded.insert(fold) }
        if let part = id.part { personal.part = part }
        open(id.section)
        notch.returnKeyboard()
        sought = id
        seeking?.cancel()
        seeking = Task { [weak self, lightingTime] in
            do { try await Task.sleep(for: lightingTime) } catch { return }
            self?.sought = nil
        }
    }

    // MARK: - Keys and accounts

    /// The key goes to the service it is from, whatever the row it was pasted in.
    func saveKey() async {
        let row = providers.editing
        guard let owner = await providers.saveDraft() else { return }
        notch.returnKeyboard()
        if owner != row {
            // The row that lights up is another one.
            let name = AIFamily(owner).name
            toast = NToastItem(L("Chave do \(name) salva", "\(name) key saved"), symbol: "key")
        }
    }

    func editKey(of id: BackendID) {
        providers.edit(id)
        notch.write(in: .settings(.ai))
    }

    func stopEditingKey() {
        providers.edit(nil)
        notch.returnKeyboard()
    }

    /// The official program does the signing in. Its command is ready to be pasted in the Terminal.
    func signIn(to id: BackendID, with command: String) {
        services.system.copyToClipboard(command)
        services.system.open(Self.terminal)
        providers.waitForSignIn(to: id)
    }

    static let terminal = URL(filePath: "/System/Applications/Utilities/Terminal.app")

    // MARK: - General

    var launchesAtLogin: Bool {
        get { isLoginItem ?? settings.settings.general.launchAtLogin }
        set { setLaunchAtLogin(newValue) }
    }

    /// Call it when the switch appears: the person can also change it in System Settings.
    func readLaunchAtLogin() { isLoginItem = services.system.launchesAtLogin }

    /// The setting only changes when macOS agrees.
    func setLaunchAtLogin(_ enabled: Bool) {
        defer { readLaunchAtLogin() }
        do {
            try services.system.setLaunchAtLogin(enabled)
            settings.settings.general.launchAtLogin = enabled
            loginProblem = nil
        } catch {
            loginProblem = L("O macOS não deixou mudar: \(error.localizedDescription)", "macOS did not allow it: \(error.localizedDescription)")
        }
    }

    var saveProblem: String? {
        guard settings.isUnsaved else { return nil }
        return L("Não consegui salvar os ajustes. As mudanças só valem até fechar o app.",
                 "The settings could not be saved. Changes only last until the app closes.")
    }

    // MARK: - Folders

    func chooseFolder(for target: FolderTarget) {
        Task { if await services.meetingControl.isInCall() { folderWaiting = target } else { pickFolder(for: target) } }
    }

    var isFolderWaiting: Bool {
        get { folderWaiting != nil }
        set { if !newValue { folderWaiting = nil } }
    }

    func pickFolder(for target: FolderTarget) {
        Task {
            let prompt = switch target {
            case .export: L("Exportar para cá", "Export here")
            case .skill, .skillFile: L("Adicionar", "Add")
            case .knowledge: L("Consultar esta", "Use this one")
            case .general, .captures, .notes, .document: L("Guardar aqui", "Save here")
            }
            let replacing = personal.replacing
            personal.replacing = nil
            guard let url = await whilePinned({
                await target == .document || target == .skillFile ? services.system.pickFile(kinds: []) : services.system.pickFolder(prompt: prompt)
            }) else { return }
            switch target {
            case .general: storage.use(url)
            case .captures: settings.settings.capture.folder = url
            case .notes: settings.settings.notes.mirrorFolder = url
            case .export: await export(to: url)
            case .skill, .skillFile: await personal.addSkills([url])
            case .knowledge, .document:
                if let replacing { await personal.replace(replacing, with: url) } else { await personal.add([url]) }
            }
        }
    }

    func choose(_ place: StorageLocation) {
        if storage.choose(place) { return }
        if let website = place.website { services.system.open(website) }
    }

    func bringFiles() {
        Task {
            guard let count = await storage.move() else { return }
            let message = count == 1 ? L("1 arquivo levado", "1 file moved") : L("\(count) arquivos levados", "\(count) files moved")
            toast = NToastItem(message, symbol: "checkmark")
        }
    }

    /// Whether the captures go with everything else. Turning it off asks for a folder of their own.
    var capturesInGeneralFolder: Bool {
        get { settings.settings.capture.folder == nil }
        set { if newValue { settings.settings.capture.folder = nil } else { chooseFolder(for: .captures) } }
    }

    /// The files stay where they are.
    func forgetNotesFolder() {
        guard let folder = settings.settings.notes.mirrorFolder else { return }
        settings.settings.notes.mirrorFolder = nil
        toast = NToastItem(L("Os arquivos ficam na pasta", "The files stay in the folder")) { [settings] in
            if settings.settings.notes.mirrorFolder == nil { settings.settings.notes.mirrorFolder = folder }
        }
    }

    /// A click in a system window counts as a click outside the panel and would close it.
    func whilePinned<Result>(_ work: () async -> Result) async -> Result {
        let wasPinned = notch.isPinned
        notch.isPinned = true
        defer { notch.isPinned = wasPinned }
        return await work()
    }

    // MARK: - Tools

    /// What runs without asking: Nocthly's own tools, then the ones of each connection.
    var allowedActions: [AllowedAction] {
        let accounts = ServiceAccounts(connections.map(\.config), catalog: services.connections.catalog())
        return settings.settings.ai.alwaysAllowedTools.map(AllowedAction.init(native:))
            + connections.flatMap(\.allowedTools).map { AllowedAction($0, source: accounts.fullName(of: $0.connection)) }
    }

    /// Runs while the list is visible.
    func watchConnections() async {
        for await states in services.connections.states() { connections = states }
    }

    func stopAllowing(_ action: AllowedAction) {
        let message = L("“\(action.title)” volta a pedir aprovação", "“\(action.title)” asks for approval again")
        if let tool = action.ofConnection {
            let undo = NToastItem(message) { [weak self] in Task { await self?.setPolicy(.allow, for: tool) } }
            Task { if await setPolicy(.ask, for: tool) { toast = undo } }
        } else if let index = settings.settings.ai.alwaysAllowedTools.firstIndex(of: action.id) {
            settings.settings.ai.alwaysAllowedTools.remove(at: index)
            toast = NToastItem(message) { [settings] in
                guard !settings.settings.ai.alwaysAllowedTools.contains(action.id) else { return }
                let count = settings.settings.ai.alwaysAllowedTools.count
                settings.settings.ai.alwaysAllowedTools.insert(action.id, at: min(index, count))
            }
        }
    }

    @discardableResult
    private func setPolicy(_ policy: ToolPolicy, for tool: AllowedTool) async -> Bool {
        do {
            try await services.connections.setPolicy(policy, for: tool.toolName, of: tool.connection.id)
            return true
        } catch {
            toast = NToastItem(error.localizedDescription, symbol: "exclamationmark.triangle")
            return false
        }
    }

    // MARK: - What was copied

    func stopLeavingOut(_ app: MacApp) {
        guard let index = clipboard.remove(app) else { return }
        toast = NToastItem(L("O que vier do \(app.name) volta a ser guardado", "What comes from \(app.name) is saved again")) { [clipboard] in
            clipboard.putBack(app, at: index)
        }
    }

    // MARK: - Meetings

    /// The apps whose calls are not told about, as the person said in a notice.
    var mutedApps: [MacApp] { settings.settings.meetings.mutedApps.map { MacApps.named($0) } }

    func unmute(_ app: MacApp) {
        guard let index = settings.settings.meetings.mutedApps.firstIndex(of: app.id) else { return }
        settings.settings.meetings.mutedApps.remove(at: index)
        toast = NToastItem(L("As chamadas do \(app.name) voltam a ter aviso", "Calls on \(app.name) are told about again")) { [settings] in
            guard !settings.settings.meetings.mutedApps.contains(app.id) else { return }
            settings.settings.meetings.mutedApps.insert(app.id, at: min(index, settings.settings.meetings.mutedApps.count))
        }
    }

    func transcribe(with engine: TranscriptionEngineID) {
        if transcription.choose(engine) { notch.write(in: .settings(.meetings)) }
    }

    /// - Parameter engine: `nil` stops.
    func editTranscriptionKey(of engine: TranscriptionEngineID?) {
        transcription.edit(engine)
        if engine == nil { notch.returnKeyboard() } else { notch.write(in: .settings(.meetings)) }
    }

    func saveTranscriptionKey() async {
        if await transcription.save() { notch.returnKeyboard() }
    }

    /// How many days a meeting stays. What is already older goes at once, so that is asked first.
    func keepMeetings(for days: Int, now: Date = Date()) async {
        let current = settings.settings.meetings.keepsDays
        guard days != current else { return }
        if days > 0, current == 0 || days < current {
            let limit = now.addingTimeInterval(-Double(days) * 86_400)
            let count = (try? await services.meetings.meetings(limit: .max))?.count { ($0.endedAt ?? .distantFuture) < limit }
            guard count == 0 else { return shortening = MeetingShortening(days: days, count: count) }
        }
        settings.settings.meetings.keepsDays = days
    }

    var isShortening: Bool {
        get { shortening != nil }
        set { if !newValue { shortening = nil } }
    }

    // MARK: - Taking everything away

    func export(to folder: URL) async {
        guard let exporter = services.exporter, !isExporting else { return }
        isExporting = true
        defer { isExporting = false }
        do {
            let place = try await exporter.export(to: folder)
            toast = NToastItem(L("Tudo exportado", "Everything exported"), symbol: "checkmark", actionTitle: L("Mostrar", "Show"), duration: 8) { [services] in
                services.system.revealInFinder(place)
            }
        } catch {
            toast = NToastItem(L("Não consegui exportar. Nada ficou na pasta.", "The export failed. Nothing was left in the folder."), symbol: "exclamationmark.triangle")
        }
    }

    // MARK: - Erasing

    func erase(_ scope: DataScope) {
        Task {
            if await erasure.erase(scope) { toast = NToastItem(ErasureText.done(scope), symbol: "checkmark") }
        }
    }
}

nonisolated extension SettingsSection {
    var title: String {
        switch self {
        case .general: L("Geral", "General")
        case .appearance: L("Aparência", "Appearance")
        case .ai: L("Inteligência", "Intelligence")
        case .assistant: L("Assistente", "Assistant")
        case .storage: L("Onde guardar", "Storage")
        case .meetings: L("Reuniões", "Meetings")
        case .capture: L("Capturas", "Captures")
        case .notes: L("Notas", "Notes")
        case .clipboard: L("Copiados", "Clipboard")
        case .player: L("Tocando agora", "Now playing")
        case .privacy: L("Privacidade", "Privacy")
        }
    }
}

extension Set<SettingsFold> {
    /// For a binding to one of them.
    subscript(isOpen fold: SettingsFold) -> Bool {
        get { contains(fold) }
        set { if newValue { insert(fold) } else { remove(fold) } }
    }
}
