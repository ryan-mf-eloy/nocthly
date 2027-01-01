import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import NocthlyShortcuts
import SwiftUI

/// Every state of the settings that is worth looking at. The first run has its own, in `OnboardingScenes`.
public enum SettingsScenes {
    public static func all() -> [SnapshotScene] {
        general + search + appearance + ai + assistant + storage + meetings + captures + notes + clipboard + player + privacy + licences + OnboardingScenes.all()
    }

    // MARK: - Building

    /// - Parameters:
    ///   - anchor: `.bottom` shows the end of a long page.
    ///   - moves: offers to bring the files when the general folder changes. It never ends.
    ///   - saves: `false` when the disk does not take the settings.
    ///   - services: replaces some of the demo services.
    ///   - preferences: changes the settings the scene starts with.
    ///   - prepare: puts the models in the state to draw.
    private static func scene(
        _ name: String, _ section: SettingsSection, anchor: UnitPoint? = nil, moves: Bool = false, saves: Bool = true,
        services change: (inout AppServices) -> Void = { _ in },
        preferences: (inout AppSettings) -> Void = { _ in },
        prepare: (SettingsModel) -> Void = { _ in }
    ) -> SnapshotScene {
        let model = model(moves: moves, saves: saves, services: change, preferences: preferences)
        model.notch.send(.open(.settings(section)))
        prepare(model)
        return SnapshotScene("settings-\(name)", size: NotchLayout.size(for: .settings(section))) {
            SettingsRootView(model: model, onboarding: OnboardingModel(shared: model, progress: .none))
                .environment(\.settingsScrollAnchor, anchor)
                .nocthlyEnvironment()
                .task { if section == .assistant { await model.services.projectDesk.reload() } }
        }
    }

    static func model(
        moves: Bool = false, saves: Bool = true, services change: (inout AppServices) -> Void, preferences: (inout AppSettings) -> Void
    ) -> SettingsModel {
        // Creating a store switches the interface to the language in it.
        let language = AppLanguage.current
        let store = SettingsStore(fileURL: saves ? nil : URL(filePath: "/dev/null/settings.json"))
        var settings = AppSettings()
        settings.general.language = language
        preferences(&settings)
        store.settings = settings
        AppLanguage.current = language

        var services = AppServices.demo()
        services.meetingControl = DemoMeetingControl(live: nil)
        services.permissions = ScenePermissions(statuses: [.microphone: .granted, .systemAudio: .granted, .calendar: .granted, .screenRecording: .granted])
        change(&services)
        let mover: StorageMover = { _, _ in
            try await Task.sleep(for: .seconds(3600))
            return 0
        }
        return SettingsModel(services: services, notch: NotchModel(), settings: store, hotkeys: .inMemory(), mover: moves ? mover : nil)
    }

    private static func named(_ settings: inout AppSettings) {
        settings.general.userName = "Beatriz Lima"
        settings.general.userAliases = ["Bia", "Bea", "Lima"]
    }

    // MARK: - Settings

    private static var general: [SnapshotScene] {
        [
            scene("general", .general),
            scene("general-shortcuts", .general) { _ in } prepare: { model in
                model.unfolded = [.shortcuts]
                model.hotkeys.set(.init(.j, modifiers: [.control, .option]), for: .ask)
            },
            scene("general-recording", .general) { _ in } prepare: { $0.recorderPreview = .recording(held: ["⌃", "⌥"]) },
            scene("general-no-shortcut", .general) { _ in } prepare: { $0.hotkeys.set(nil, for: .toggle) },
            scene("general-not-saved", .general, saves: false),
            scene("general-login-refused", .general) { $0.system = SceneSystem(.hidden) } prepare: { $0.setLaunchAtLogin(true) },
            recorder,
        ]
    }

    /// The recorder in its states, which a still picture of the page cannot show.
    private static var recorder: SnapshotScene {
        let store = HotkeyStore.inMemory()
        return SnapshotScene("settings-recorder", size: CGSize(width: 520, height: 560)) {
            SettingsLines {
                SettingsRow(L("Em repouso", "At rest")) { NShortcutRecorder(hotkey: .toggle, size: .medium, store: store) }
                recorderRow(L("Na lista", "In a list"), store, nil)
                recorderRow(L("Gravando", "Recording"), store, .recording(held: []))
                recorderRow(L("Teclas seguradas", "Keys held"), store, .recording(held: ["⌃", "⌥"]))
                recorderRow(L("Sem modificador", "No modifier"), store, .rejected(.needsModifier))
                recorderRow(L("Do macOS", "Taken by macOS"), store, .rejected(.usedBySystem(keys: L("⌘Espaço", "⌘Space"))))
                recorderRow(L("Repetido", "Repeated"), store, .rejected(.usedByNocthly(keys: "⌃⌥5", .record)))
            }
            .padding(NTheme.Space.xl)
            .nocthlyEnvironment()
        }
    }

    private static func recorderRow(_ title: String, _ store: HotkeyStore, _ preview: NShortcutRecorder.Preview?) -> some View {
        SettingsRow(title) { NShortcutRecorder(hotkey: .toggle, store: store, preview: preview) }
    }

    private static var search: [SnapshotScene] {
        [
            scene("search", .general) { _ in } prepare: { $0.query = L("pasta", "folder") },
            scene("search-nothing", .general) { _ in } prepare: { $0.query = L("impressora", "printer") },
            // Where Return leads: the fold is open and the line is lit.
            scene("search-found", .general, preferences: named, prepare: { model in
                model.lightingTime = .seconds(3600)
                model.seek(.insights)
            }),
        ]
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
        let strong = DemoModels.standard
        func chosen(_ settings: inout AppSettings) {
            settings.ai.models = [.assistant: strong]
            settings.ai.efforts = [strong: .high]
        }
        return [
            scene("ai", .ai, preferences: chosen),
            scene("ai-checking", .ai) { services in
                services.backends = BackendID.allCases.map { SceneBackend(id: $0, behaviour: .checking) }
            },
            scene("ai-nothing", .ai) { services in
                services.backends = [
                    DemoBackend(id: .anthropicAPI, state: .needsKey), DemoBackend(id: .openAIAPI, state: .needsKey),
                    DemoBackend(id: .geminiAPI, state: .needsKey),
                    DemoBackend(id: .appleOnDevice, state: .unavailable(reason: L(
                        "Ligue o Apple Intelligence nos Ajustes do Sistema.", "Turn on Apple Intelligence in System Settings."
                    ))),
                ]
            },
            scene("ai-secrets-closed", .ai) { services in
                services.secretsDesk = .closed
                services.backends = [
                    DemoBackend(id: .anthropicAPI, state: .unavailable(reason: SecretsClosed().localizedDescription)),
                    DemoBackend(id: .openAIAPI, state: .unavailable(reason: SecretsClosed().localizedDescription)),
                    DemoBackend(id: .geminiAPI, state: .unavailable(reason: SecretsClosed().localizedDescription)),
                    DemoBackend(id: .appleOnDevice, state: .ready(detail: nil)),
                ]
            },
            scene("ai-key", .ai) { _ in } prepare: { $0.providers.edit(.geminiAPI) },
            scene("ai-key-wrong", .ai) { _ in } prepare: { model in
                model.providers.edit(.anthropicAPI)
                model.providers.draft = "sk-ant-oat01-sample"
                _ = model.providers.checkDraft()
            },
            // A key of OpenAI pasted in the line of Gemini.
            scene("ai-key-recognised", .ai) { services in
                services.backends = services.backends.map { $0.id == .openAIAPI ? SceneBackend(id: .openAIAPI, behaviour: .works) : $0 }
            } prepare: { model in
                model.providers.edit(.geminiAPI)
                model.providers.draft = "sk-proj-sample"
                Task { await model.saveKey() }
            },
            scene("ai-key-refused", .ai) { services in
                services.backends = [
                    SceneBackend(id: .anthropicAPI, behaviour: .refusesKey), DemoBackend(id: .openAIAPI, state: .needsKey),
                    DemoBackend(id: .appleOnDevice, state: .ready(detail: nil)),
                ]
            },
            // Another one was pasted, and the one that was there stays.
            scene("ai-key-not-taken", .ai) { services in
                services.backends = services.backends.map { $0.id == .openAIAPI ? SceneBackend(id: .openAIAPI, behaviour: .refusesKey) : $0 }
            } prepare: { model in
                model.providers.edit(.openAIAPI)
                model.providers.draft = "sk-proj-sample"
                Task { await model.saveKey() }
            },
            scene("ai-signing-in", .ai) { _ in } prepare: { $0.providers.waitForSignIn(to: .codexCLI) },
            scene("ai-key-remove", .ai) { _ in } prepare: { $0.providers.removing = .anthropicAPI },
            scene("ai-key-stuck", .ai) { $0.secrets = SceneSecrets() } prepare: { model in
                Task { await model.providers.removeKey(of: .anthropicAPI) }
            },
            scene("ai-model", .ai, preferences: chosen, prepare: { $0.choosing = .assistant }),
            scene("ai-more", .ai, anchor: .bottom) { _ in } preferences: { settings in
                chosen(&settings)
                settings.ai.models[.quick] = ModelRef(backend: .codexCLI, model: "")
            } prepare: {
                $0.unfolded = [.answers]
            },
        ]
    }

    private static var assistant: [SnapshotScene] {
        func known(_ settings: inout AppSettings) {
            named(&settings)
            settings.assistant.role = L("Cuido do produto de um app de saúde", "I run the product of a health app")
            settings.assistant.tone = .direct
        }
        func troubled(_ services: inout AppServices) {
            var folder = DemoData.knowledge[1], file = DemoData.knowledge[2], notes = DemoData.knowledge[3]
            folder.state = .failed(.missing)
            file.state = .failed(.locked)
            notes.state = .ready
            var waiting = DemoData.knowledge[0]
            waiting.state = .waiting
            services.knowledge = DemoKnowledge([waiting, folder, file, notes])
        }
        func shows(_ part: PersonalModel.Part) -> (SettingsModel) -> Void { { $0.personal.part = part } }
        func nothing(_ services: inout AppServices) {
            (services.knowledge, services.glossary, services.memories) = (DemoKnowledge([]), DemoGlossary([]), DemoMemories([]))
            services.skills = DemoSkills([])
        }
        return [
            scene("assistant", .assistant, preferences: known),
            scene("assistant-new", .assistant),
            scene("assistant-instructions", .assistant, anchor: .bottom, preferences: { settings in
                known(&settings)
                (settings.assistant.tone, settings.assistant.length, settings.assistant.language) = (.friendly, .detailed, "pt-BR")
                settings.ai.instructions = L("Comece pela conclusão. Valores sempre em reais.", "Start with the conclusion. Amounts always in dollars.")
            }, prepare: { $0.unfolded = [.instructions] }),
            scene("assistant-skills", .assistant, prepare: shows(.skills)),
            scene("assistant-skills-empty", .assistant, services: nothing, prepare: shows(.skills)),
            scene("assistant-skills-writing", .assistant, prepare: { model in
                model.personal.part = .skills
                let skill = DemoData.skills[0]
                model.personal.writingSkill = PersonalModel.SkillWriting(skill: skill, text: DemoSkills([skill]).text(of: skill))
            }),
            scene("assistant-knowledge", .assistant, prepare: shows(.knowledge)),
            scene("assistant-knowledge-empty", .assistant, services: nothing, prepare: shows(.knowledge)),
            scene("assistant-knowledge-problems", .assistant, services: troubled, prepare: shows(.knowledge)),
            scene("assistant-knowledge-text", .assistant, prepare: { model in
                model.personal.part = .knowledge
                model.personal.writing = PersonalModel.Writing(
                    title: L("Como a gente escreve", "How we write"),
                    text: L("Frases curtas. Sem jargão com cliente. Um pedido por mensagem.", "Short sentences. No jargon with customers. One request per message.")
                )
            }),
            scene("assistant-glossary", .assistant, prepare: { model in
                model.personal.part = .glossary
                model.personal.line = L("NPS: nota que o cliente dá", "NPS: how customers rate us")
            }),
            scene("assistant-glossary-empty", .assistant, services: nothing, prepare: shows(.glossary)),
            scene("assistant-glossary-term", .assistant, prepare: { model in
                model.personal.part = .glossary
                model.personal.open = DemoData.terms[1].id
            }),
            scene("assistant-memory", .assistant, prepare: shows(.memory)),
            scene("assistant-memory-empty", .assistant, services: nothing, prepare: shows(.memory)),
            scene("assistant-memory-changing", .assistant, preferences: { $0.assistant.memory = .automatic }, prepare: { model in
                model.personal.part = .memory
                model.personal.open = DemoData.memories[1].id
            }),
            scene("assistant-memory-off", .assistant, preferences: { $0.assistant.memory = .off }, prepare: shows(.memory)),
        ]
    }

    private static var storage: [SnapshotScene] {
        let cloud = URL.homeDirectory.appending(path: "Library/CloudStorage")
        let drive = cloud.appending(path: "GoogleDrive-ana@example.com/My Drive/Nocthly")
        return [
            scene("storage", .storage),
            scene("storage-drive", .storage) { _ in } preferences: { $0.storage.folder = drive },
            scene("storage-offline", .storage) { _ in } preferences: { $0.storage.folder = cloud.appending(path: "Dropbox/Nocthly") },
            // A disk that is not connected. The service of the demos refuses every folder with this word.
            scene("storage-gone", .storage) { _ in } preferences: { $0.storage.folder = URL(filePath: "/Volumes/Old Dropbox/Nocthly") },
            scene("storage-move", .storage, moves: true) { _ in } prepare: { $0.storage.use(drive) },
            scene("storage-moving", .storage, moves: true) { _ in } prepare: { model in
                model.storage.use(drive)
                Task { await model.storage.move() }
            },
            scene("storage-own-folders", .storage) { _ in } preferences: { settings in
                settings.capture.folder = .homeDirectory.appending(path: "Desktop/Prints")
                settings.notes.mirrorFolder = .homeDirectory.appending(path: "Documents/Vault")
            },
            scene("storage-in-a-call", .storage) { _ in } prepare: { $0.folderWaiting = .general },
        ]
    }

    private static var meetings: [SnapshotScene] {
        [
            scene("meetings", .meetings, preferences: named),
            scene("meetings-no-name", .meetings) { _ in } preferences: { $0.meetings.engine = .multilingual },
            scene("meetings-more", .meetings, anchor: .bottom, preferences: named, prepare: { $0.unfolded = [.meetings] }),
            // Told twice, never, and with no calendar to tell of.
            scene("meetings-before-two", .meetings) { _ in } preferences: { settings in
                named(&settings)
                settings.meetings.minutesBefore = [5, 30]
            },
            scene("meetings-before-off", .meetings) { _ in } preferences: { settings in
                named(&settings)
                settings.meetings.minutesBefore = []
            },
            scene("meetings-before-no-calendar", .meetings, services: { services in
                services.permissions = ScenePermissions(statuses: [.microphone: .granted, .systemAudio: .granted])
                services.calendar = DemoCalendar([])
            }, preferences: named),
            // The key of a service: about to be pasted, turned down, and in use.
            scene("meetings-service-key", .meetings, preferences: named, prepare: { $0.transcription.edit(.deepgram) }),
            scene("meetings-service-refused", .meetings, services: { $0.transcriptionKeys = SceneTranscriptionKeys() }, preferences: named, prepare: { model in
                model.transcription.edit(.elevenLabs)
                model.transcription.draft = "sk_0000000000000000000000000000"
                Task { await model.saveTranscriptionKey() }
            }),
            scene("meetings-service", .meetings) { _ in } preferences: { settings in
                named(&settings)
                settings.meetings.engine = .deepgram
            },
            scene("meetings-muted", .meetings, anchor: .bottom) { _ in } preferences: { settings in
                named(&settings)
                settings.meetings.mutedApps = ["com.apple.FaceTime", "com.apple.Safari"]
            } prepare: {
                $0.unfolded = [.meetings]
            },
            scene("meetings-shorter", .meetings, anchor: .bottom) { _ in } prepare: {
                $0.unfolded = [.meetings]
                $0.shortening = MeetingShortening(days: 30, count: 12)
            },
        ]
    }

    private static var captures: [SnapshotScene] {
        [
            scene("captures", .capture),
            scene("captures-more", .capture, anchor: .bottom) { _ in } preferences: {
                $0.capture.folder = .homeDirectory.appending(path: "Desktop/Prints")
            } prepare: {
                $0.unfolded = [.recordings]
            },
        ]
    }

    private static var notes: [SnapshotScene] {
        [
            scene("notes", .notes),
            scene("notes-folder", .notes) { _ in } preferences: { settings in
                settings.notes.mirrorFolder = .homeDirectory.appending(path: "Documents/Vault/Nocthly")
                settings.notes.fontSize = 22
            },
        ]
    }

    private static var clipboard: [SnapshotScene] {
        func on(_ settings: inout AppSettings) {
            settings.clipboard.isEnabled = true
            settings.clipboard.excludedApps = ["com.apple.MobileSMS"]
        }
        func answers(_ state: ClipboardStatus.State) -> (inout AppServices) -> Void { { $0.clipboard = DemoClipboard(.init(state: state)) } }
        func hasApps(_ model: SettingsModel) { model.clipboard.find = { SceneApps.all } }
        return [
            scene("clipboard", .clipboard, preferences: on, prepare: hasApps),
            scene("clipboard-off", .clipboard, services: answers(.off), prepare: hasApps),
            scene("clipboard-no-previews", .clipboard, preferences: { settings in
                on(&settings)
                settings.clipboard.previewsLinks = false
            }, prepare: hasApps),
            scene("clipboard-paused", .clipboard, services: answers(.paused(until: DemoData.now.addingTimeInterval(3_600))), preferences: on, prepare: hasApps),
            scene("clipboard-blocked", .clipboard, services: answers(.blocked), preferences: on, prepare: hasApps),
            scene("clipboard-apps", .clipboard, preferences: on, prepare: { model in
                hasApps(model)
                model.clipboard.isChoosing = true
            }),
            scene("clipboard-shorter", .clipboard, preferences: on, prepare: { model in
                hasApps(model)
                model.clipboard.shortening = .init(days: 1, count: 42)
            }),
            scene("clipboard-erase", .clipboard, anchor: .bottom, preferences: on, prepare: { model in
                hasApps(model)
                model.erasure.asking = .clips
            }),
        ]
    }

    private static var player: [SnapshotScene] {
        [
            scene("player", .player),
            scene("player-off", .player, services: { $0.media = DemoMedia(nil, state: .off) }, preferences: { $0.player.isEnabled = false }),
            scene("player-some-apps", .player, services: { $0.media = DemoMedia(nil, state: .someApps) }, preferences: { $0.player.usesOnlyOfficialWays = true }),
            scene("player-denied", .player, services: { $0.media = DemoMedia(nil, state: .denied(app: "Spotify")) }),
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
            scene("privacy-testing", .privacy) { services in
                let system = SceneSystem(.inconclusive(reason: ""))
                system.isProbing = true
                services.system = system
            },
            scene("privacy-visible", .privacy) { $0.system = SceneSystem(.notGuaranteed) },
            scene("privacy-no-permission", .privacy) { services in
                services.system = SceneSystem(.inconclusive(reason: ""))
                services.permissions = ScenePermissions(statuses: [:])
            },
            scene("privacy-permissions", .privacy, anchor: UnitPoint(x: 0.5, y: 0.55)) {
                $0.permissions = ScenePermissions(statuses: [.microphone: .granted, .calendar: .denied, .screenRecording: .denied])
            },
            scene("privacy-off", .privacy) {
                $0.system = SceneSystem(.off)
            } preferences: {
                $0.privacy.hidesFromCapture = false
            },
            scene("privacy-tools", .privacy, anchor: .bottom) {
                $0.connections = DemoConnections(connections)
            } preferences: {
                $0.ai.alwaysAllowedTools = ["notes_create"]
            },
            scene("privacy-data", .privacy, anchor: .bottom) {
                $0.updates = SceneUpdates()
            } prepare: {
                $0.unfolded = [.erasure]
                check($0)
            },
            scene("privacy-data-meeting", .privacy, anchor: .bottom) {
                $0.meetingControl = DemoMeetingControl(live: DemoData.live)
                $0.updates = SceneUpdates(isOffline: true)
            } prepare: {
                $0.unfolded = [.erasure]
                check($0)
            },
            scene("privacy-erase", .privacy, anchor: .bottom) { _ in } preferences: {
                $0.storage.keepsNotes = true
            } prepare: {
                $0.erasure.asking = .everything
            },
            scene("privacy-update", .privacy, anchor: .bottom) { _ in } prepare: { check($0) },
        ]
    }

    private static var licences: [SnapshotScene] {
        [
            scene("licences", .privacy) { _ in } prepare: { model in
                // There is no app around a scene. The pictures are taken from the root of the repository.
                model.licencesFile = URL(filePath: "App/Resources/THIRD_PARTY_NOTICES.txt")
                model.show(.licences)
            },
        ]
    }

    private static func check(_ model: SettingsModel) { Task { await model.updates.check() } }
}
