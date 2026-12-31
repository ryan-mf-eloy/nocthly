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
    /// A folder is about to be chosen during a call, where the system's picker would be seen.
    var folderWaiting: FolderTarget?
    private(set) var toolNames = ToolNames()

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
        get { settings.settings.general.launchAtLogin }
        set { setLaunchAtLogin(newValue) }
    }

    /// The setting only changes when macOS agrees.
    func setLaunchAtLogin(_ enabled: Bool) {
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
        if calls.isInCall { folderWaiting = target } else { pickFolder(for: target) }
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

    func loadToolNames() async { toolNames = ToolNames(connections: await services.connections.currentStates()) }

    func removeAlwaysAllowed(_ name: String) {
        guard let index = settings.settings.ai.alwaysAllowedTools.firstIndex(of: name) else { return }
        settings.settings.ai.alwaysAllowedTools.remove(at: index)
        let title = toolNames[name].title
        toast = NToastItem(L("“\(title)” volta a pedir aprovação", "“\(title)” asks for approval again")) { [settings] in
            guard !settings.settings.ai.alwaysAllowedTools.contains(name) else { return }
            let count = settings.settings.ai.alwaysAllowedTools.count
            settings.settings.ai.alwaysAllowedTools.insert(name, at: min(index, count))
        }
    }

    // MARK: - Erasing

    func erase(_ scope: DataScope) {
        Task {
            let isDone = await erasure.erase(scope)
            // Even when something else could not be erased.
            if scope == .everything { await dropOrphanedApprovals() }
            if isDone { toast = NToastItem(ErasureText.done(scope), symbol: "checkmark") }
        }
    }

    /// "Always allow" goes away with the connection it was given to. Only the name of the tool is kept, so another
    /// service connected later with the same name would act without asking.
    private func dropOrphanedApprovals() async {
        guard await services.connections.currentStates().isEmpty else { return }
        settings.settings.ai.alwaysAllowedTools.removeAll { !ToolNames.isNative($0) }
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
