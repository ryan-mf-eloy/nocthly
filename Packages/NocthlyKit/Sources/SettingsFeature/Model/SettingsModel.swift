import Foundation
import NocthlyCore
import NocthlyDesign
import NocthlyShortcuts
import Observation

/// What the settings sections share. Lives as long as the screen; does nothing until a section loads its part.
@Observable
final class SettingsModel {
    enum FolderTarget { case mirror, captures }

    let services: AppServices
    let settings: SettingsStore
    let notch: NotchModel
    let hotkeys: HotkeyStore
    let providers: ProvidersModel
    let permissions: PermissionsModel
    let stealth: StealthModel
    let erasure: ErasureModel
    let updates: UpdatesModel
    let calls: CallWatch

    var toast: NToastItem?
    private(set) var loginProblem: String?
    private var isLoginItem: Bool?
    /// A folder is about to be chosen during a call, where the system's picker would be seen.
    var folderWaiting: FolderTarget?
    private var connections: [ConnectionState] = []

    init(services: AppServices, notch: NotchModel, settings: SettingsStore, hotkeys: HotkeyStore = .shared) {
        self.services = services
        self.settings = settings
        self.notch = notch
        self.hotkeys = hotkeys
        providers = ProvidersModel(backends: services.backends, secrets: services.secrets, settings: settings)
        permissions = PermissionsModel(service: services.permissions)
        stealth = StealthModel(system: services.system, settings: settings)
        erasure = ErasureModel(eraser: services.eraser)
        updates = UpdatesModel(checker: services.updates)
        calls = CallWatch(control: services.meetingControl)
    }

    func open(_ section: SettingsSection) { notch.send(.open(.settings(section))) }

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

    // MARK: - Folders

    func chooseFolder(for target: FolderTarget) {
        Task { if await services.meetingControl.isInCall() { folderWaiting = target } else { pickFolder(for: target) } }
    }

    var isFolderWaiting: Bool {
        get { folderWaiting != nil }
        set { if !newValue { folderWaiting = nil } }
    }

    func pickFolder(for target: FolderTarget) {
        let prompt = switch target {
        case .mirror: L("Espelhar aqui", "Mirror here")
        case .captures: L("Salvar aqui", "Save here")
        }
        Task {
            guard let url = await whilePinned({ await services.system.pickFolder(prompt: prompt) }) else { return }
            switch target {
            case .mirror: settings.settings.notes.mirrorFolder = url
            case .captures: settings.settings.capture.folder = url
            }
        }
    }

    /// The files stay where they are.
    func stopMirroring() {
        guard let folder = settings.settings.notes.mirrorFolder else { return }
        settings.settings.notes.mirrorFolder = nil
        toast = NToastItem(
            L("Espelho desligado. Os arquivos ficam na pasta.", "Mirroring is off. The files stay in the folder.")
        ) { [settings] in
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
        settings.settings.ai.alwaysAllowedTools.map(AllowedAction.init(native:))
            + connections.flatMap(\.allowedTools).map(AllowedAction.init)
    }

    /// Runs while the list is visible.
    func watchConnections() async {
        for await states in services.connections.states() { connections = states }
    }

    func stopAllowing(_ action: AllowedAction) {
        let message = L("“\(action.title)” volta a pedir aprovação", "“\(action.title)” asks for approval again")
        if let tool = action.ofConnection {
            Task {
                guard await setPolicy(.ask, for: tool) else { return }
                toast = NToastItem(message) { [weak self] in Task { await self?.setPolicy(.allow, for: tool) } }
            }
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

    // MARK: - Erasing

    func erase(_ scope: DataScope) {
        Task {
            if await erasure.erase(scope) { toast = NToastItem(ErasureText.done(scope), symbol: "checkmark") }
        }
    }
}

extension SettingsSection {
    var title: String {
        switch self {
        case .general: L("Geral", "General")
        case .appearance: L("Aparência", "Appearance")
        case .ai: L("IA", "AI")
        case .meetings: L("Reuniões", "Meetings")
        case .notes: L("Notas", "Notes")
        case .capture: L("Capturas", "Captures")
        case .privacy: L("Privacidade", "Privacy")
        case .about: L("Sobre", "About")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "circle.lefthalf.filled"
        case .ai: "sparkles"
        case .meetings: "person.2"
        case .notes: "note.text"
        case .capture: "camera.viewfinder"
        case .privacy: "hand.raised"
        case .about: "info.circle"
        }
    }
}

/// Paths the way Finder shows them.
nonisolated enum FolderText {
    static func path(_ url: URL, home: URL = .homeDirectory) -> String {
        let path = url.standardizedFileURL.path(percentEncoded: false)
        let root = home.standardizedFileURL.path(percentEncoded: false)
        let trimmed = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        let base = root.hasSuffix("/") ? String(root.dropLast()) : root
        guard trimmed == base || trimmed.hasPrefix(base + "/") else { return trimmed }
        return "~" + trimmed.dropFirst(base.count)
    }

    static var defaultCaptures: URL { .picturesDirectory.appending(path: "Nocthly", directoryHint: .isDirectory) }
}
