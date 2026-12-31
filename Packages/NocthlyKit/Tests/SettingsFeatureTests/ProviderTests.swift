import Foundation
import NocthlyCore
import NocthlyDemo
import Testing
@testable import SettingsFeature

@MainActor
@Suite("Provider presentation")
struct ProviderPresentationTests {
    @Test func showsThatItIsCheckingUntilThereIsAnAnswer() {
        let state = ProviderPresentation(.openAIAPI, availability: nil)
        #expect(state.tone == .working)
        #expect(state.action == nil)
    }

    @Test func aKeyIsOnlyEverShownAsConfigured() {
        inLanguage(.portuguese) {
            let state = ProviderPresentation(.anthropicAPI, availability: .ready(detail: "sk-ant-api03-abc"))
            #expect(state.status == "Chave configurada")
            #expect(state.detail == nil)
            #expect(state.action == .manageKey)
        }
    }

    @Test func subscriptionsShowTheAccount() {
        inLanguage(.english) {
            #expect(ProviderPresentation(.claudeCLI, availability: .ready(detail: "Max")).status == "Ready, Max account")
            #expect(ProviderPresentation(.codexCLI, availability: .ready(detail: nil)).status == "Ready")
            #expect(ProviderPresentation(.codexCLI, availability: .ready(detail: "")).status == "Ready")
        }
    }

    @Test func eachStateHasOneAction() throws {
        #expect(ProviderPresentation(.geminiAPI, availability: .needsKey).action == .addKey)
        #expect(ProviderPresentation(.codexCLI, availability: .needsLogin(command: "codex login")).action == .copyCommand("codex login"))
        let page = try #require(URL(string: "https://antigravity.google"))
        #expect(ProviderPresentation(.antigravityCLI, availability: .notInstalled(installHint: page.absoluteString)).action == .install(page))
        let unavailable = ProviderPresentation(.appleOnDevice, availability: .unavailable(reason: "Not here"))
        #expect(unavailable.detail == "Not here")
        #expect(unavailable.action == .checkAgain)
        #expect(ProviderPresentation(.appleOnDevice, availability: .ready(detail: nil)).action == nil)
    }

    @Test func onlySecurePagesBecomeLinks() {
        for hint in ["http://example.com", "file:///bin/sh", "brew install codex"] {
            let state = ProviderPresentation(.codexCLI, availability: .notInstalled(installHint: hint))
            #expect(state.action == .checkAgain)
            #expect(state.detail == hint)
        }
    }

    @Test func aRefusedKeyIsNotReady() {
        let state = ProviderPresentation(.openAIAPI, availability: .ready(detail: nil), refusal: "Refused")
        #expect(state.tone == .attention)
        #expect(state.detail == "Refused")
        #expect(state.action == .manageKey)
    }

    @Test func saysHowClaudeAgentIsPaidAndWhatAnthropicRecommends() {
        inLanguage(.english) {
            #expect(BackendID.claudeCLI.billingNote == "Usage counts on your subscription. The API key is what Anthropic recommends for third-party apps.")
            #expect(BackendID.anthropicAPI.billingNote == nil)
        }
    }

    @Test func recognisesTheKeyOfAnotherService() {
        #expect(KeyCheck.problem(with: "sk-ant-api03-x", for: .anthropicAPI) == nil)
        #expect(KeyCheck.problem(with: "sk-ant-api03-x", for: .openAIAPI) != nil)
        #expect(KeyCheck.problem(with: "AIzaSyX", for: .openAIAPI) != nil)
        #expect(KeyCheck.problem(with: "sk-something", for: .openAIAPI) == nil)
        #expect(KeyCheck.problem(with: "two words", for: .geminiAPI) != nil)
    }
}

@MainActor
@Suite("Providers")
struct ProvidersModelTests {
    private func make(_ secrets: any SecretStore = InMemorySecretStore()) -> (ProvidersModel, SettingsStore) {
        let settings = SettingsStore(fileURL: nil)
        let backends: [any AgentBackend] = [
            KeyBackend(id: .anthropicAPI, secrets: secrets), KeyBackend(id: .openAIAPI, secrets: secrets),
            DemoBackend(id: .appleOnDevice, state: .ready(detail: nil)),
        ]
        return (ProvidersModel(backends: backends, secrets: secrets, settings: settings), settings)
    }

    @Test func savesTheKeyAndChecksIt() async throws {
        let secrets = InMemorySecretStore()
        let (model, _) = make(secrets)
        await model.load()
        #expect(model.ready == [.appleOnDevice])

        model.edit(.anthropicAPI)
        model.draft = "  right\n"
        await model.saveDraft()
        #expect(secrets.secret(for: "anthropicAPI") == "right")
        #expect(model.editing == nil && model.draft.isEmpty)
        #expect(model.isReady(.anthropicAPI))
        #expect(ModelChoices.name(of: ModelRef(backend: .anthropicAPI, model: "m1"), in: model.models) == "Model One")
    }

    @Test func aKeyTheServiceRefusesIsNotReady() async {
        let (model, _) = make()
        model.edit(.openAIAPI)
        model.draft = "wrong"
        await model.saveDraft()
        #expect(!model.isReady(.openAIAPI))
        #expect(model.presentation(for: .openAIAPI).tone == .attention)
    }

    @Test func aKeyOfAnotherServiceIsNotSaved() async {
        let secrets = InMemorySecretStore()
        let (model, _) = make(secrets)
        model.edit(.openAIAPI)
        model.draft = "sk-ant-x"
        await model.saveDraft()
        #expect(secrets.secret(for: "openAIAPI") == nil)
        #expect(model.draftProblem != nil)
        #expect(model.editing == .openAIAPI)
    }

    @Test func keepsWhatWasTypedWhenTheKeychainFails() async {
        let (model, _) = make(BrokenSecrets())
        model.edit(.openAIAPI)
        model.draft = "sk-1"
        await model.saveDraft()
        #expect(model.draft == "sk-1")
        #expect(model.draftProblem?.contains("sk-1") == false)
    }

    @Test func removingAKeyFreesThePurposesThatUsedIt() async {
        let secrets = InMemorySecretStore(["anthropicAPI": "right"])
        let (model, settings) = make(secrets)
        settings.settings.ai.models = [
            .assistant: ModelRef(backend: .anthropicAPI, model: "m1"), .quick: ModelRef(backend: .appleOnDevice, model: ""),
        ]
        await model.load()
        await model.removeKey(of: .anthropicAPI)
        #expect(secrets.secret(for: "anthropicAPI") == nil)
        #expect(model.states[.anthropicAPI] == .needsKey)
        #expect(settings.settings.ai.models.keys.sorted { $0.rawValue < $1.rawValue } == [.quick])
    }

    @Test func saysWhenTheKeychainKeepsAKey() async {
        let (model, settings) = make(BrokenSecrets())
        settings.settings.ai.models = [.assistant: ModelRef(backend: .openAIAPI, model: "m1")]
        await model.removeKey(of: .openAIAPI)
        #expect(model.stuckKey == .openAIAPI)
        // The key is still there, and so is the choice that uses it.
        #expect(settings.settings.ai.models[.assistant]?.backend == .openAIAPI)
        model.edit(.openAIAPI)
        #expect(model.stuckKey == nil)
    }

    @Test func choosingAProviderKeepsAModelAlreadyChosenInIt() async {
        let (model, settings) = make(InMemorySecretStore(["anthropicAPI": "right"]))
        await model.load()
        #expect(model.current == .anthropicAPI)
        model.use(.appleOnDevice)
        #expect(settings.settings.ai.models[.assistant] == ModelRef(backend: .appleOnDevice, model: ""))
        settings.settings.ai.models[.assistant] = ModelRef(backend: .anthropicAPI, model: "m1")
        model.use(.anthropicAPI)
        #expect(settings.settings.ai.models[.assistant]?.model == "m1")
    }

    @Test func anUnknownModelShowsItsOwnID() {
        inLanguage(.english) {
            #expect(ModelChoices.name(of: ModelRef(backend: .openAIAPI, model: "gpt-x"), in: [:]) == "gpt-x")
            #expect(ModelChoices.name(of: ModelRef(backend: .claudeCLI, model: ""), in: [:]) == "Claude Agent default")
        }
    }
}
