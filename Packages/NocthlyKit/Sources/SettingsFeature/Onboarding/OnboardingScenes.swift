import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import NocthlyShortcuts
import SwiftUI

/// The three steps of the first run, in the moments that matter.
enum OnboardingScenes {
    static func all() -> [SnapshotScene] { shortcut + ai + abilities }

    private static func scene(
        _ name: String, _ step: OnboardingFlow.Step, services change: (inout AppServices) -> Void = { _ in },
        prepare: (OnboardingModel) -> Void = { _ in }
    ) -> SnapshotScene {
        let model = SettingsScenes.model(services: change, preferences: { _ in })
        model.notch.send(.open(.onboarding))
        let onboarding = OnboardingModel(shared: model, progress: .none, step: step, accountName: "Beatriz Lima")
        prepare(onboarding)
        return SnapshotScene("onboarding-\(name)", size: NotchLayout.size(for: .onboarding)) {
            SettingsRootView(model: model, onboarding: onboarding)
                .environment(\.onboardingSkipsWaking, true)
                .environment(\.onboardingToday, DemoData.now)
                .nocthlyEnvironment()
        }
    }

    private static var shortcut: [SnapshotScene] {
        [
            scene("1-shortcut", .shortcut),
            scene("1-shortcut-holding", .shortcut) { _ in } prepare: { $0.keysPreview = (nil, ["⌃", "⌥"]) },
            scene("1-shortcut-pressed", .shortcut) { _ in } prepare: { model in
                model.keysPreview = (nil, ["⌃", "⌥", "N"])
                // The applause would go on to the next step before the picture is taken.
                model.pressed(goesOn: false)
            },
            scene("1-shortcut-recording", .shortcut) { _ in } prepare: { model in
                model.keysPreview = (.recording(held: ["⌘", "⇧"]), [])
                model.recorder(.started)
            },
            scene("1-shortcut-taken", .shortcut) { _ in } prepare: { model in
                let problem = ShortcutProblem.usedBySystem(keys: L("⌘ Espaço", "⌘ Space"))
                model.keysPreview = (.rejected(problem), [])
                model.recorder(.started)
                model.recorder(.rejected(problem))
            },
        ]
    }

    private static let nothing: [any AgentBackend] = [
        DemoBackend(id: .claudeCLI, state: .needsLogin(command: "claude auth login")), DemoBackend(id: .anthropicAPI, state: .needsKey),
        DemoBackend(id: .codexCLI, state: .notInstalled(installHint: "")), DemoBackend(id: .openAIAPI, state: .needsKey),
        DemoBackend(id: .antigravityCLI, state: .notInstalled(installHint: "")), DemoBackend(id: .geminiAPI, state: .needsKey),
        DemoBackend(id: .appleOnDevice, state: .unavailable(reason: "")),
    ]

    private static func having(_ ready: BackendID...) -> [any AgentBackend] {
        nothing.map { ready.contains($0.id) ? DemoBackend(id: $0.id, state: .ready(detail: nil)) : $0 }
    }

    private static var ai: [SnapshotScene] {
        [
            scene("2-ai", .ai) { $0.backends = having(.claudeCLI, .appleOnDevice) },
            scene("2-ai-looking", .ai) { services in
                services.backends = BackendID.allCases.map { SceneBackend(id: $0, behaviour: .checking) }
            },
            scene("2-ai-another", .ai) { $0.backends = having(.claudeCLI, .codexCLI, .appleOnDevice) } prepare: { model in
                select(.chatGPT, in: model)
            },
            scene("2-ai-only-mac", .ai) { $0.backends = having(.appleOnDevice) },
            scene("2-ai-nothing", .ai) { $0.backends = nothing },
            scene("2-ai-key", .ai) { $0.backends = having(.appleOnDevice) } prepare: { model in
                select(.claude, in: model)
            },
            scene("2-ai-key-whose", .ai) { $0.backends = nothing } prepare: { model in
                Task {
                    await model.ai.look()
                    model.ai.key = "sk-0123456789abcdefghijklmnop"
                    await model.ai.submit()
                }
            },
            scene("2-ai-key-refused", .ai) { services in
                services.backends = nothing.map { $0.id == .openAIAPI ? SceneBackend(id: .openAIAPI, behaviour: .refusesKey) : $0 }
            } prepare: { model in
                Task {
                    await model.ai.look()
                    model.ai.key = "sk-proj-0123456789abcdefghijklmnop"
                    await model.ai.submit()
                }
            },
        ]
    }

    /// Clicks on a logo once everybody has answered.
    private static func select(_ maker: OnboardingAI.Maker, in model: OnboardingModel) {
        Task {
            await model.ai.look()
            model.ai.point(at: maker)
        }
    }

    private static var abilities: [SnapshotScene] {
        [
            scene("3-abilities", .abilities) { $0.permissions = ScenePermissions(statuses: [:]) },
            scene("3-abilities-some", .abilities) { services in
                services.permissions = ScenePermissions(statuses: [.microphone: .granted, .systemAudio: .granted])
            },
            scene("3-abilities-half", .abilities) { services in
                services.permissions = ScenePermissions(statuses: [.microphone: .granted, .systemAudio: .denied, .calendar: .granted])
            },
            scene("3-abilities-all", .abilities) { $0.permissions = ScenePermissions(statuses: [:], fallback: .granted) },
        ]
    }
}
