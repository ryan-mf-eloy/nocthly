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
            #expect(BackendID.claudeCLI.billingNote == "Usage counts on your subscription. Anthropic recommends the API key for apps like this one.")
            #expect(BackendID.anthropicAPI.billingNote == nil)
        }
    }

    @Test func recognisesWhoseKeyItIs() {
        #expect(KeyCheck.owner(of: "sk-ant-api03-x") == .anthropicAPI)
        #expect(KeyCheck.owner(of: "sk-proj-x") == .openAIAPI)
        #expect(KeyCheck.owner(of: "AIzaSyX") == .geminiAPI)
        // Other services use this start too, so the field it was pasted in decides.
        #expect(KeyCheck.owner(of: "sk-something") == nil)
    }

    @Test func refusesWhatIsNotAKey() {
        #expect(KeyCheck.problem(with: "two words") != nil)
        #expect(KeyCheck.problem(with: "sk-ant-oat01-x") != nil)
        #expect(KeyCheck.problem(with: "  sk-ant-api03-x\n") == nil)
    }

    @Test func tellsPastingFromTyping() {
        let key = "sk-ant-api03-" + String(repeating: "x", count: 40)
        #expect(KeyCheck.isPasted("", key))
        #expect(!KeyCheck.isPasted("sk-ant", "sk-ant-"))
        #expect(!KeyCheck.isPasted(key, String(key.dropLast())))
        #expect(!KeyCheck.isPasted("", "please paste the key that you copied here"))
    }
}

@MainActor
@Suite("Makers of models")
struct AIFamilyTests {
    private let page = "https://antigravity.google"

    @Test func theSubscriptionComesBeforeTheKey() {
        inLanguage(.english) {
            let both = FamilyPresentation(.claude, states: [.claudeCLI: .ready(detail: "Max"), .anthropicAPI: .ready(detail: nil)])
            #expect(both.tone == .ready && both.action == nil)
            #expect(both.status == "Subscription and key")
            #expect(both.extras.contains(.removeKey(.anthropicAPI)))
            let plan = FamilyPresentation(.claude, states: [.claudeCLI: .ready(detail: "Max"), .anthropicAPI: .needsKey])
            #expect(plan.status == "Max subscription")
            #expect(plan.extras.first == .pasteKey(.anthropicAPI))
            let key = FamilyPresentation(.claude, states: [.claudeCLI: .needsLogin(command: "x"), .anthropicAPI: .ready(detail: nil)])
            #expect(key.status == "With your key")
            #expect(key.extras.contains(.signIn(.claudeCLI, command: "x")))
        }
    }

    /// A program that is here only needs one step; a key is still in the menu.
    @Test func asksToSignInBeforeAskingForAKey() {
        let state = FamilyPresentation(.chatGPT, states: [.codexCLI: .needsLogin(command: "codex login"), .openAIAPI: .needsKey])
        #expect(state.action == .signIn(.codexCLI, command: "codex login"))
        #expect(state.extras.contains(.pasteKey(.openAIAPI)))
    }

    @Test func withoutAProgramOnlyAKeyIsAskedFor() throws {
        let state = FamilyPresentation(.gemini, states: [.antigravityCLI: .notInstalled(installHint: page), .geminiAPI: .needsKey])
        #expect(state.action == .pasteKey(.geminiAPI))
        #expect(state.status == nil)
        let url = try #require(URL(string: page))
        #expect(state.extras.first == .install(url))
        // Only a page that nobody on the way can change becomes a link.
        let unsafe = FamilyPresentation(.gemini, states: [.antigravityCLI: .notInstalled(installHint: "file:///bin/sh"), .geminiAPI: .needsKey])
        #expect(unsafe.extras == [.checkAgain(.antigravityCLI)])
    }

    /// One way that works is enough to say so. Otherwise nothing is said until both have answered.
    @Test func waitsForBothWaysBeforeAskingForAnything() {
        let early = FamilyPresentation(.claude, states: [.anthropicAPI: .needsKey], checking: [.claudeCLI])
        #expect(early.tone == .working && early.action == nil)
        let works = FamilyPresentation(.claude, states: [.claudeCLI: .ready(detail: nil)], checking: [.anthropicAPI])
        #expect(works.tone == .ready)
    }

    @Test func aRefusedKeyIsAskedForAgain() {
        let state = FamilyPresentation(.chatGPT, states: [.openAIAPI: .ready(detail: nil)], refusals: [.openAIAPI: "no"])
        #expect(state.tone == .attention)
        #expect(state.action == .pasteKey(.openAIAPI))
        #expect(state.extras.contains(.removeKey(.openAIAPI)))
    }

    @Test func theModelOfTheMacSaysWhyItIsNotThere() {
        #expect(FamilyPresentation(.mac, states: [.appleOnDevice: .ready(detail: nil)]).tone == .ready)
        let state = FamilyPresentation(.mac, states: [.appleOnDevice: .unavailable(reason: "Turn it on")])
        #expect(state.status == "Turn it on")
        #expect(state.action == .checkAgain(.appleOnDevice))
    }

    @Test func everyProviderIsInOneFamily() {
        for id in BackendID.allCases {
            let family = AIFamily(id)
            #expect(id == .appleOnDevice || family.key == id || family.subscription == id)
        }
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

    @Test func aKeyGoesToItsOwnServiceWhateverTheField() async {
        let secrets = InMemorySecretStore()
        let (model, _) = make(secrets)
        model.edit(.openAIAPI)
        model.draft = "sk-ant-x"
        #expect(await model.saveDraft() == .anthropicAPI)
        #expect(secrets.secret(for: "openAIAPI") == nil)
        #expect(secrets.secret(for: "anthropicAPI") == "sk-ant-x")
        #expect(model.editing == nil)
        // The service did not accept it, so nothing says that it works.
        #expect(model.connected == nil)
    }

    @Test func whatHasJustBegunToWorkIsMarked() async {
        let (model, _) = make()
        model.edit(.anthropicAPI)
        model.draft = "right"
        await model.saveDraft()
        #expect(model.connected == .anthropicAPI)
        model.edit(.openAIAPI)
        #expect(model.connected == nil)
    }

    @Test func theSignInOfASubscriptionIsNotSavedAsAKey() async {
        let secrets = InMemorySecretStore()
        let (model, _) = make(secrets)
        model.edit(.anthropicAPI)
        model.draft = "sk-ant-oat01-x"
        #expect(await model.saveDraft() == nil)
        #expect(secrets.secret(for: "anthropicAPI") == nil)
        #expect(model.draftProblem != nil && model.editing == .anthropicAPI)
    }

    @Test func noticesThatThePersonSignedIn() async {
        let program = ProgramBackend(id: .claudeCLI, refusals: 2)
        let model = ProvidersModel(
            backends: [program], secrets: InMemorySecretStore(), settings: SettingsStore(fileURL: nil), signInPace: .milliseconds(1)
        )
        await model.load()
        #expect(model.presentation(for: .claude).action == .signIn(.claudeCLI, command: "claude auth login"))
        model.waitForSignIn(to: .claudeCLI)
        await model.followSignIn()
        #expect(model.isReady(.claudeCLI))
        #expect(model.connected == .claudeCLI && model.signingIn == nil)
        #expect(program.asked.withLock { $0 } == 3)
    }

    @Test func onlyMakersWithAProviderAreShown() {
        #expect(make().0.families == [.claude, .chatGPT, .mac])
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
        settings.settings.ai.efforts = [
            ModelRef(backend: .anthropicAPI, model: "m1"): .high, ModelRef(backend: .openAIAPI, model: "m2"): .low,
        ]
        await model.load()
        await model.removeKey(of: .anthropicAPI)
        #expect(secrets.secret(for: "anthropicAPI") == nil)
        #expect(model.states[.anthropicAPI] == .needsKey)
        #expect(settings.settings.ai.models.keys.sorted { $0.rawValue < $1.rawValue } == [.quick])
        #expect(settings.settings.ai.efforts.keys.map(\.backend) == [.openAIAPI])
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

    /// The summary is part of a meeting, until someone wants another model for it.
    @Test func theSummaryFollowsTheModelOfTheMeetings() {
        let first = ModelRef(backend: .anthropicAPI, model: "a"), second = ModelRef(backend: .openAIAPI, model: "b")
        var models: [ModelPurpose: ModelRef] = [:]
        ModelChoices.choose(first, for: .meetingAnswer, in: &models)
        #expect(models == [.meetingAnswer: first, .summary: first])
        ModelChoices.choose(second, for: .summary, in: &models)
        ModelChoices.choose(nil, for: .meetingAnswer, in: &models)
        #expect(models == [.summary: second])
    }

    @Test func theLevelBelongsToTheModel() {
        let model = makeModel()
        let ref = ModelRef(backend: .anthropicAPI, model: "a")
        model.choices[effortOf: .assistant] = .high
        #expect(model.settings.settings.ai.efforts.isEmpty)
        model.choices[.assistant] = ref
        model.choices[effortOf: .assistant] = .high
        #expect(model.settings.settings.ai.efforts == [ref: .high])
        model.choices[effortOf: .assistant] = nil
        #expect(model.settings.settings.ai.efforts.isEmpty)
    }

    @Test func signingInIsOneClickAway() {
        let system = FakeSystem()
        let model = makeModel { $0.system = system }
        model.signIn(to: .codexCLI, with: "codex login")
        #expect(system.copied == ["codex login"])
        #expect(system.opened == [SettingsModel.terminal])
        #expect(model.providers.signingIn == .codexCLI)
    }

    @Test func aSavedKeyGivesTheKeyboardBack() async {
        let model = makeModel()
        model.editKey(of: .openAIAPI)
        #expect(model.notch.hasKeyboard)
        model.providers.draft = "sk-ant-sample"
        await model.saveKey()
        #expect(!model.notch.hasKeyboard)
        // It was pasted in the line of another service, which has to be said.
        #expect(model.toast != nil)
    }
}
