import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyShortcuts
import Testing
@testable import SettingsFeature

@Suite("Onboarding flow")
struct OnboardingFlowTests {
    @Test func goesThroughThreeStepsAndFinishes() {
        var flow = OnboardingFlow()
        var seen: [OnboardingFlow.Step] = []
        while !flow.isFinished {
            seen.append(flow.step)
            flow.advance(from: flow.step)
        }
        #expect(seen == [.shortcut, .ai, .abilities])
    }

    @Test func aSecondPressDoesNotSkipAStep() {
        var flow = OnboardingFlow()
        flow.advance(from: .shortcut)
        flow.advance(from: .shortcut)
        #expect(flow.step == .ai)
    }

    @Test func thereIsNothingBeforeTheFirstStep() {
        var flow = OnboardingFlow(step: .ai)
        flow.goBack()
        #expect(flow.step == .shortcut && !flow.canGoBack)
        flow.goBack()
        #expect(flow.step == .shortcut)
    }

    @Test func canBeLeftFromAnyStep() {
        for step in OnboardingFlow.Step.allCases {
            var flow = OnboardingFlow(step: step)
            flow.finish()
            #expect(flow.isFinished && !flow.canGoBack)
        }
    }
}

@MainActor
@Suite("Onboarding")
struct OnboardingModelTests {
    /// Keeps the step like the real one, in memory.
    @MainActor private final class Memory {
        var step: OnboardingFlow.Step?
        var progress: OnboardingProgress { OnboardingProgress(load: { self.step }, save: { self.step = $0 }) }
    }

    private func make(
        _ step: OnboardingFlow.Step? = nil, progress: OnboardingProgress = .none, name: String = "", _ change: (inout AppServices) -> Void = { _ in }
    ) -> OnboardingModel {
        let shared = makeModel(change)
        shared.notch.send(.open(.onboarding))
        return OnboardingModel(shared: shared, progress: progress, step: step, accountName: name)
    }

    @Test func startingFoldsIntoTheNotchAndSaysWhere() {
        let model = make(.abilities)
        model.act(on: .abilities)
        #expect(model.shared.settings.settings.general.didOnboard)
        #expect(!model.shared.notch.state.isExpanded)
        #expect(model.shared.notch.state.phase == .compact(.greeting))
    }

    @Test func skippingCountsAsDoneFromAnyStep() {
        for step in OnboardingFlow.Step.allCases {
            let model = make(step)
            model.skip()
            #expect(model.shared.settings.settings.general.didOnboard)
            #expect(model.shared.notch.state.phase == .compact(.greeting))
        }
    }

    /// The shortcut opens what was open before, and that was the first run.
    @Test(arguments: [true, false])
    func afterItEndsTheShortcutOpensHome(skips: Bool) {
        let model = make(.abilities), notch = model.shared.notch
        if skips { model.skip() } else { model.act(on: .abilities) }
        notch.send(.toggle)
        #expect(notch.state.phase == .expanded(.home))
    }

    /// Closed half way, it goes on from there.
    @Test func beforeItEndsTheShortcutOpensItAgain() {
        let model = make(.ai), notch = model.shared.notch
        notch.send(.toggle)
        notch.send(.toggle)
        #expect(notch.state.phase == .expanded(.onboarding))
        #expect(model.step == .ai)
    }

    @Test func everyStepCanBePassedWithoutDoingAnything() {
        let model = make { $0.backends = [] }
        for step in OnboardingFlow.Step.allCases {
            #expect(!model.actionTitle.isEmpty)
            model.act(on: step)
        }
        #expect(model.shared.settings.settings.general.didOnboard)
    }

    @Test func resumesWhereItStoppedAndForgetsAtTheEnd() {
        let memory = Memory()
        let model = make(progress: memory.progress)
        model.act(on: .shortcut)
        model.act(on: .ai)
        #expect(memory.step == .abilities)

        // macOS quits the app to give it the screen.
        let again = make(progress: memory.progress)
        #expect(again.step == .abilities)
        again.skip()
        #expect(memory.step == nil)
    }

    @Test func startsOverWhenOpenedAgain() {
        let model = make(.abilities)
        model.begin()
        #expect(model.step == .abilities)
        model.skip()
        model.begin()
        #expect(model.step == .shortcut)
    }

    @Test func theNameComesFromTheMac() {
        let model = make(name: "Beatriz Lima ")
        model.begin()
        #expect(model.shared.settings.settings.general.userName == "Beatriz Lima")

        let known = make(name: "Beatriz Lima")
        known.shared.settings.settings.general.userName = "Bia"
        known.begin()
        #expect(known.shared.settings.settings.general.userName == "Bia")
    }

    // MARK: - Shortcut

    @Test func pressingTheShortcutGoesOn() async throws {
        let model = make(.shortcut)
        model.pressed()
        #expect(model.isPressed && model.hops == 1 && model.step == .shortcut)
        // By itself. A busy machine may take longer than the applause.
        for _ in 0..<5_000 where model.step == .shortcut { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.step == .ai && !model.isPressed)
    }

    @Test func theButtonDuringTheApplauseDoesNotSkipAStep() async throws {
        let model = make(.shortcut)
        model.pressed()
        model.act(on: .shortcut)
        model.goBack()
        try await Task.sleep(for: OnboardingModel.applause + .milliseconds(400))
        #expect(model.step == .shortcut)
    }

    @Test func theKeysThatRecordAShortcutAreNotACall() {
        let model = make(.shortcut)
        model.recorder(.started)
        model.pressed()
        #expect(!model.isPressed)

        let start = ContinuousClock.now
        model.recorder(.saved)
        model.recorder(.stopped)
        model.pressed(at: start, goesOn: false)
        #expect(!model.isPressed)
        model.pressed(at: start + .seconds(2), goesOn: false)
        #expect(model.isPressed)
    }

    @Test func thereIsAlwaysAWayIn() {
        let model = make(.shortcut)
        model.hotkeys.set(nil, for: .toggle)
        model.recorder(.removed)
        #expect(model.hotkeys[.toggle] != nil)

        model.hotkeys.set(nil, for: .toggle)
        model.skip()
        #expect(model.hotkeys[.toggle] != nil)
    }

    @Test func theFaceAndTheCaptionFollowTheKeys() {
        inLanguage(.english) {
            let model = make(.shortcut)
            #expect(model.shortcutCaption == "Press to call me.")
            model.isPointingAtKeys = true
            #expect(model.shortcutCaption == "Click to change.")
            model.recorder(.started)
            #expect(model.mood == .listening && model.shortcutCaption == "Press the new keys.")
            model.recorder(.rejected(.needsModifier))
            #expect(model.mood == .error && model.shortcutCaption == ShortcutProblem.needsModifier.message)
            model.recorder(.stopped)
            #expect(model.mood == .neutral)
        }
    }

    // MARK: - Going back

    @Test func goingBackClosesTheKeyFirst() async {
        let model = make(.ai) { $0.backends = [DemoBackend(id: .anthropicAPI, state: .needsKey)] }
        await model.ai.look()
        model.ai.point(at: .claude)
        model.ai.key = "half"
        #expect(model.goBack())
        #expect(model.step == .ai && model.ai.opened == nil && model.ai.key.isEmpty)
        #expect(model.goBack())
        #expect(model.step == .shortcut)
        #expect(!model.goBack())
    }

    @Test func leavingTheStepForgetsAKeyHalfTyped() async {
        let model = make(.ai) { $0.backends = [DemoBackend(id: .anthropicAPI, state: .needsKey)] }
        await model.ai.look()
        model.ai.key = "half"
        model.act(on: .ai)
        #expect(model.ai.key.isEmpty)
    }

    // MARK: - Abilities

    @Test func oneClickAsksForEverythingAnAbilityNeeds() async {
        let model = make(.abilities) { $0.permissions = FakePermissions([:]) }
        model.allow(.hear)
        await settle { model.permissions.phase(of: Ability.hear.kinds).isGranted }
        #expect(model.permissions.phase(of: .microphone) == .granted)
        #expect(model.permissions.phase(of: .systemAudio) == .granted)
        #expect(model.permissions.phase(of: .calendar) == .idle)
    }

    @Test func aRefusalStopsBeforeTheNextQuestion() async {
        let model = make(.abilities) { $0.permissions = FakePermissions([:], answers: [.microphone: .denied]) }
        model.allow(.hear)
        await settle { model.permissions.phase(of: .microphone) == .blocked(.denied) }
        #expect(model.permissions.phase(of: .microphone) == .blocked(.denied))
        #expect(model.permissions.phase(of: .systemAudio) == .idle)
    }
}

@Suite("Pasted keys")
struct PastedKeyTests {
    @Test(arguments: [
        ("sk-ant-api03-abc", BackendID.anthropicAPI), ("sk-proj-abc", .openAIAPI), ("sk-svcacct-abc", .openAIAPI), ("AIzaSyAbc", .geminiAPI),
        ("AQ.Ab8", .geminiAPI),
    ])
    func knowsWhoseItIs(key: String, owner: BackendID) {
        #expect(PastedKey(key).owner == owner)
    }

    @Test(arguments: [
        "  sk-ant-api03-abc\n", "\"sk-ant-api03-abc\"", "export ANTHROPIC_API_KEY=sk-ant-api03-abc", "ANTHROPIC_API_KEY='sk-ant-api03-abc';",
    ])
    func findsTheKeyInWhatCameWithIt(text: String) {
        #expect(PastedKey(text).text == "sk-ant-api03-abc")
    }

    @Test func doesNotGuess() {
        #expect(PastedKey("sk-0123456789").owner == nil)
        #expect(PastedKey("sk-0123456789").mistake == nil)
        #expect(PastedKey("a sentence that was copied").mistake != nil)
        #expect(PastedKey("sk-ant-oat01-abc").mistake != nil)
    }

    @Test func tellsPastingFromTyping() {
        #expect(PastedKey.isPasted(from: "", to: "sk-ant-api03-0123456789"))
        #expect(!PastedKey.isPasted(from: "sk-ant-api03-012345678", to: "sk-ant-api03-0123456789"))
        #expect(!PastedKey.isPasted(from: "sk-ant-api03-0123456789", to: ""))
    }
}

@MainActor
@Suite("First AI")
struct OnboardingAITests {
    private func make(
        _ states: [BackendID: BackendAvailability], keys: [String: String] = [:], live: [BackendID] = [], settings: SettingsStore? = nil
    ) -> (ai: OnboardingAI, secrets: InMemorySecretStore, settings: SettingsStore) {
        let secrets = InMemorySecretStore(keys), settings = settings ?? SettingsStore(fileURL: nil)
        let backends: [any AgentBackend] = live.map { KeyBackend(id: $0, secrets: secrets) } + states.map { DemoBackend(id: $0.key, state: $0.value) }
        return (OnboardingAI(backends: backends, secrets: secrets, settings: settings, signInPace: .milliseconds(5)), secrets, settings)
    }

    @Test func usesTheFirstThatIsReady() async {
        let (ai, _, settings) = make([.claudeCLI: .ready(detail: nil), .codexCLI: .ready(detail: nil), .appleOnDevice: .ready(detail: nil)])
        #expect(ai.isLooking && ai.best == nil && !ai.isAskingForKey)
        await ai.look()
        #expect(ai.best == .claude && !ai.isLooking && !ai.isAskingForKey)
        ai.use()
        #expect(settings.settings.ai.models[.assistant] == ModelRef(backend: .claudeCLI, model: ""))
    }

    @Test func aClickChoosesAnother() async {
        let (ai, _, settings) = make([.claudeCLI: .ready(detail: nil), .codexCLI: .ready(detail: nil)])
        await ai.look()
        ai.point(at: .chatGPT)
        #expect(ai.best == .chatGPT)
        ai.use()
        #expect(settings.settings.ai.models[.assistant]?.backend == .codexCLI)
    }

    @Test func thePlanGoesBeforeTheKey() async {
        let (ai, _, _) = make([.claudeCLI: .ready(detail: nil), .anthropicAPI: .ready(detail: nil)])
        await ai.look()
        #expect(ai.state(of: .claude) == .ready(.claudeCLI))
    }

    @Test func aChoiceAlreadyMadeStays() async {
        let settings = SettingsStore(fileURL: nil)
        settings.settings.ai.models[.assistant] = ModelRef(backend: .codexCLI, model: "deep")
        let (ai, _, _) = make([.claudeCLI: .ready(detail: nil), .codexCLI: .ready(detail: nil)], settings: settings)
        await ai.look()
        #expect(ai.best == .chatGPT)
        ai.use()
        #expect(settings.settings.ai.models[.assistant]?.model == "deep")
    }

    @Test func withNothingTheKeyIsAskedForAtOnce() async {
        let (ai, _, _) = make([.claudeCLI: .needsLogin(command: "claude auth login"), .anthropicAPI: .needsKey, .appleOnDevice: .unavailable(reason: "off")])
        await ai.look()
        #expect(ai.best == nil && ai.isAskingForKey)
        #expect(ai.state(of: .claude) == .needsKey(login: "claude auth login"))
        #expect(ai.state(of: .mac) == .unavailable("off"))
        ai.point(at: .mac)
        #expect(ai.problem == "off")
    }

    @Test func aPastedKeyIsRecognisedKeptAndTried() async {
        let (ai, secrets, _) = make([.appleOnDevice: .ready(detail: nil)], live: [.anthropicAPI, .openAIAPI])
        await ai.look()
        ai.point(at: .chatGPT)
        #expect(ai.isAskingForKey)
        // Another maker's logo was clicked, and the key itself says whose it is.
        ai.key = "sk-ant-api03-0123456789"
        await ai.submit()
        #expect(secrets.secret(for: "openAIAPI") == nil)
        // `KeyBackend` only accepts "right".
        #expect(ai.problem != nil && secrets.secret(for: "anthropicAPI") == nil)
        // The field cannot be read, so what was refused must not be in front of the next one.
        #expect(ai.key.isEmpty)
        ai.keyChanged(from: "sk-ant-api03-0123456789")
        #expect(ai.problem != nil)
        #expect(ai.best == .mac)
    }

    @Test func aKeyThatWorksBecomesTheTick() async {
        let (ai, secrets, _) = make([.appleOnDevice: .ready(detail: nil)], live: [.openAIAPI])
        await ai.look()
        ai.point(at: .chatGPT)
        ai.key = "right"
        await ai.submit()
        #expect(secrets.secret(for: "openAIAPI") == "right")
        #expect(ai.state(of: .chatGPT) == .ready(.openAIAPI))
        #expect(ai.best == .chatGPT && ai.opened == nil && ai.key.isEmpty && ai.problem == nil)
    }

    @Test func anUnknownKeyIsAnsweredWithAClick() async {
        let (ai, secrets, _) = make([:], live: [.openAIAPI, .geminiAPI])
        await ai.look()
        ai.key = "right"
        await ai.submit()
        #expect(ai.isAskingWhose && secrets.secret(for: "geminiAPI") == nil)
        ai.point(at: .gemini)
        await settle { ai.best == .gemini }
        #expect(secrets.secret(for: "geminiAPI") == "right" && ai.best == .gemini)
    }

    @Test func aSavedKeyThatStoppedWorkingIsAskedForAgain() async {
        let (ai, secrets, _) = make([:], keys: ["anthropicAPI": "old"], live: [.anthropicAPI])
        await ai.look()
        #expect(ai.state(of: .claude) == .needsKey(login: nil))
        ai.point(at: .claude)
        ai.key = "right"
        await ai.submit()
        #expect(ai.best == .claude && secrets.secret(for: "anthropicAPI") == "right")
    }

    @Test func aLockedKeychainIsExplained() async {
        let settings = SettingsStore(fileURL: nil)
        let ai = OnboardingAI(backends: [DemoBackend(id: .openAIAPI, state: .needsKey)], secrets: BrokenSecrets(), settings: settings)
        await ai.look()
        ai.point(at: .chatGPT)
        ai.key = "sk-proj-abc"
        await ai.submit()
        #expect(ai.problem != nil && ai.best == nil && ai.key == "sk-proj-abc")
    }

    @Test func noticesWhenThePersonSignsIn() async {
        let program = SignInBackend(id: .claudeCLI)
        let ai = OnboardingAI(
            backends: [program, DemoBackend(id: .anthropicAPI, state: .needsKey)], secrets: InMemorySecretStore(),
            settings: SettingsStore(fileURL: nil), signInPace: .milliseconds(5)
        )
        await ai.look()
        ai.point(at: .claude)
        #expect(ai.login == "sign in")
        ai.startSignIn()
        let watch = Task { await ai.watchSignIn() }
        program.isSignedIn.withLock { $0 = true }
        await watch.value
        #expect(ai.best == .claude && ai.signingIn == nil && !ai.isAskingForKey)
    }
}

/// Ready once the person has signed in to its program.
private final class SignInBackend: AgentBackend {
    let id: BackendID
    let isSignedIn = MutexBox(false)
    var runsToolLoop: Bool { true }

    init(id: BackendID) { self.id = id }
    func availability() -> BackendAvailability { isSignedIn.withLock { $0 } ? .ready(detail: nil) : .needsLogin(command: "sign in") }
    func models() -> [ModelInfo] { [] }
    func stream(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, any Error> { AsyncThrowingStream { $0.finish() } }
}
