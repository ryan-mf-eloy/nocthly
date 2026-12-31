import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import NocthlyShortcuts
import SwiftUI

/// Every state of the settings and of the first run that is worth looking at.
public enum SettingsScenes {
    public static func all() -> [SnapshotScene] {
        general + appearance + ai + meetings + notes + privacy + about + firstRun
    }

    // MARK: - Building

    /// - Parameters:
    ///   - anchor: `.bottom` shows the end of a long page.
    ///   - services: replaces some of the demo services.
    ///   - preferences: changes the settings the scene starts with.
    ///   - prepare: puts the models in the state to draw.
    private static func scene(
        _ name: String, _ section: SettingsSection, anchor: UnitPoint? = nil,
        services change: (inout AppServices) -> Void = { _ in },
        preferences: (inout AppSettings) -> Void = { _ in },
        prepare: (SettingsModel) -> Void = { _ in }
    ) -> SnapshotScene {
        let model = model(services: change, preferences: preferences)
        model.notch.send(.open(.settings(section)))
        prepare(model)
        return SnapshotScene("settings-\(name)", size: NotchLayout.size(for: .settings(section))) {
            SettingsRootView(model: model, onboarding: OnboardingModel(shared: model, progress: .none))
                .environment(\.settingsScrollAnchor, anchor)
                .nocthlyEnvironment()
        }
    }

    private static func step(
        _ name: String, _ step: OnboardingFlow.Step,
        services change: (inout AppServices) -> Void = { _ in },
        preferences: (inout AppSettings) -> Void = { _ in },
        prepare: (OnboardingModel) -> Void = { _ in }
    ) -> SnapshotScene {
        let model = model(services: change, preferences: preferences)
        model.notch.send(.open(.onboarding))
        let onboarding = OnboardingModel(shared: model, progress: .none, step: step)
        prepare(onboarding)
        return SnapshotScene("onboarding-\(name)", size: NotchLayout.size(for: .onboarding)) {
            SettingsRootView(model: model, onboarding: onboarding)
                .environment(\.onboardingSkipsWaking, true)
                .nocthlyEnvironment()
        }
    }

    private static func model(
        services change: (inout AppServices) -> Void, preferences: (inout AppSettings) -> Void
    ) -> SettingsModel {
        // Creating a store switches the interface to the language in it.
        let language = AppLanguage.current
        let store = SettingsStore(fileURL: nil)
        var settings = AppSettings()
        settings.general.language = language
        preferences(&settings)
        store.settings = settings
        AppLanguage.current = language

        var services = AppServices.demo()
        services.meetingControl = DemoMeetingControl(live: nil)
        services.permissions = ScenePermissions(statuses: [.microphone: .granted, .calendar: .granted, .screenRecording: .granted])
        change(&services)
        return SettingsModel(services: services, notch: NotchModel(), settings: store, hotkeys: .inMemory())
    }

    private static func named(_ settings: inout AppSettings) {
        settings.general.userName = "Beatriz Lima"
        settings.general.userAliases = ["Bia", "Bea", "Lima"]
    }

    // MARK: - Settings

    private static var general: [SnapshotScene] {
        [
            scene("general", .general),
            scene("general-shortcuts", .general, anchor: .bottom) { _ in } prepare: { model in
                model.hotkeys.set(nil, for: .toggle)
            },
            scene("general-login-refused", .general) {
                $0.system = SceneSystem(.hidden)
            } prepare: { model in
                model.setLaunchAtLogin(true)
            },
            recorder,
        ]
    }

    /// The recorder in its states, which a still picture of the page cannot show.
    private static var recorder: SnapshotScene {
        let store = HotkeyStore.inMemory()
        return SnapshotScene("settings-recorder", size: CGSize(width: 560, height: 540)) {
            VStack(spacing: NTheme.Space.xl) {
                SettingsGroup {
                    recorderRow(L("Em repouso", "At rest"), store, nil)
                    recorderRow(L("Gravando", "Recording"), store, .recording(held: []))
                    recorderRow(L("Teclas seguradas", "Keys held"), store, .recording(held: ["⌃", "⌥"]))
                    recorderRow(L("Sem modificador", "No modifier"), store, .rejected(.needsModifier))
                    recorderRow(L("Do macOS", "Taken by macOS"), store, .rejected(.usedBySystem(keys: "⌘Space")))
                    recorderRow(L("Repetido", "Repeated"), store, .rejected(.usedByNocthly(keys: "⌃⌥5", .record)))
                }
            }
            .padding(NTheme.Space.xl)
            .nocthlyEnvironment()
        }
    }

    private static func recorderRow(_ title: String, _ store: HotkeyStore, _ preview: NShortcutRecorder.Preview?) -> some View {
        SettingsRow(title) { NShortcutRecorder(hotkey: .toggle, store: store, preview: preview) }
    }

    private static var appearance: [SnapshotScene] {
        [
            scene("appearance", .appearance),
            scene("appearance-gradient", .appearance) { _ in } preferences: { settings in
                settings.appearance.background = .gradient
                settings.appearance.translucency = 0.7
            },
        ]
    }

    private static var ai: [SnapshotScene] {
        [
            scene("ai", .ai),
            scene("ai-models", .ai, anchor: .bottom) { _ in } preferences: { settings in
                settings.ai.models = [
                    .assistant: ModelRef(backend: .anthropicAPI, model: "smart"), .quick: ModelRef(backend: .codexCLI, model: ""),
                ]
                settings.ai.instructions = L("Seja breve. Escreva em português do Brasil.", "Be brief. Write in plain English.")
            },
            scene("ai-checking", .ai) { services in
                services.backends = BackendID.allCases.map { SceneBackend(id: $0, behaviour: .checking) }
            },
            scene("ai-key", .ai) { _ in } prepare: { model in
                model.providers.edit(.openAIAPI)
            },
            scene("ai-key-wrong", .ai) { _ in } prepare: { model in
                model.providers.edit(.openAIAPI)
                model.providers.draft = "sk-ant-sample"
                _ = model.providers.checkDraft()
            },
            scene("ai-key-refused", .ai) { services in
                services.backends[0] = SceneBackend(id: .anthropicAPI, behaviour: .refusesKey)
            },
            scene("ai-key-remove", .ai) { _ in } prepare: { $0.providers.removing = .anthropicAPI },
            scene("ai-key-stuck", .ai) { $0.secrets = SceneSecrets() } prepare: { model in
                Task { await model.providers.removeKey(of: .anthropicAPI) }
            },
        ]
    }

    private static var meetings: [SnapshotScene] {
        [
            scene("meetings", .meetings, preferences: named),
            scene("meetings-no-name", .meetings, anchor: .bottom) { _ in } preferences: { $0.meetings.engine = .multilingual },
        ]
    }

    private static var notes: [SnapshotScene] {
        [
            scene("notes", .notes),
            scene("notes-mirror", .notes) { _ in } preferences: { settings in
                settings.notes.mirrorFolder = .homeDirectory.appending(path: "Documents/Vault/Nocthly")
                settings.notes.fontSize = 18
            },
            scene("notes-in-a-call", .notes) { _ in } prepare: { $0.folderWaiting = .mirror },
            scene("captures", .capture),
            scene("captures-recording", .capture, anchor: .bottom),
        ]
    }

    private static var privacy: [SnapshotScene] {
        let connections = DemoData.connections.map { state in
            var state = state
            if state.config.catalogID == "notion" { state.config.policies["notion-search"] = .allow }
            if state.config.catalogID == "linear" { state.config.policies["create_issue"] = .allow }
            return state
        }
        return [
            scene("privacy", .privacy),
            scene("privacy-visible", .privacy) { $0.system = SceneSystem(.notGuaranteed) },
            scene("privacy-no-permission", .privacy) { services in
                services.system = SceneSystem(.inconclusive(reason: ""))
                services.permissions = ScenePermissions(statuses: [:])
            },
            scene("privacy-off", .privacy) {
                $0.system = SceneSystem(.off)
            } preferences: {
                $0.privacy.hidesFromCapture = false
            },
            scene("privacy-data", .privacy, anchor: .bottom) {
                $0.connections = DemoConnections(connections)
            } preferences: {
                $0.ai.alwaysAllowedTools = ["notes_create"]
            },
            scene("privacy-data-empty", .privacy, anchor: .bottom) { $0.eraser = DemoEraser(isEmpty: true) },
            scene("privacy-data-meeting", .privacy, anchor: .bottom) { $0.meetingControl = DemoMeetingControl(live: DemoData.live) },
            scene("privacy-erase", .privacy, anchor: .bottom) { _ in } preferences: {
                $0.notes.mirrorFolder = .homeDirectory.appending(path: "Documents")
            } prepare: {
                $0.erasure.asking = .everything
            },
        ]
    }

    private static var about: [SnapshotScene] {
        [
            scene("about", .about),
            scene("about-update", .about) { _ in } prepare: { check($0) },
            scene("about-up-to-date", .about) { $0.updates = SceneUpdates() } prepare: { check($0) },
            scene("about-offline", .about) { $0.updates = SceneUpdates(isOffline: true) } prepare: { check($0) },
        ]
    }

    private static func check(_ model: SettingsModel) { Task { await model.updates.check() } }

    // MARK: - First run

    private static var firstRun: [SnapshotScene] {
        [
            step("1-welcome", .welcome),
            step("2-shortcut", .shortcut),
            step("2-shortcut-recording", .shortcut) { _ in } prepare: { model in
                model.recorderPreview = .recording(held: ["⌃", "⌥"])
                model.recorder(.started)
            },
            step("2-shortcut-rejected", .shortcut) { _ in } prepare: { model in
                model.recorderPreview = .rejected(.usedByNocthly(keys: "⌃⌥5", .record))
                model.recorder(.started)
                model.recorder(.rejected(.usedByNocthly(keys: "⌃⌥5", .record)))
            },
            step("2-shortcut-works", .shortcut) { _ in } prepare: { $0.pressed() },
            step("3-ai", .ai),
            step("3-ai-searching", .ai) { services in
                services.backends = BackendID.allCases.map { SceneBackend(id: $0, behaviour: .checking) }
            },
            step("3-ai-nothing", .ai) { services in
                services.backends = [
                    DemoBackend(id: .anthropicAPI, state: .needsKey), DemoBackend(id: .openAIAPI, state: .needsKey),
                    DemoBackend(id: .claudeCLI, state: .needsLogin(command: "claude auth login")),
                ]
            },
            step("3-ai-key", .ai) { services in
                services.backends = [DemoBackend(id: .anthropicAPI, state: .needsKey), DemoBackend(id: .openAIAPI, state: .needsKey)]
            } prepare: {
                $0.shared.providers.edit(.anthropicAPI)
            },
            step("4-name", .name),
            step("4-name-filled", .name, preferences: named),
            step("5-permissions", .permissions) { $0.permissions = ScenePermissions(statuses: [:]) },
            step("5-permissions-mixed", .permissions) { services in
                services.permissions = ScenePermissions(statuses: [.microphone: .granted, .speechRecognition: .denied])
            },
            step("6-hiding", .stealth),
            step("6-hiding-testing", .stealth) { services in
                let system = SceneSystem(.inconclusive(reason: ""))
                system.isProbing = true
                services.system = system
            },
            step("6-hiding-visible", .stealth) { $0.system = SceneSystem(.notGuaranteed) },
            step("6-hiding-no-permission", .stealth) { services in
                services.system = SceneSystem(.inconclusive(reason: ""))
                services.permissions = ScenePermissions(statuses: [:])
            },
            step("7-done", .done),
            step("skip", .ai) { _ in } prepare: { $0.isAskingToSkip = true },
        ]
    }
}
