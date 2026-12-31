import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyShortcuts
import Testing
@testable import SettingsFeature

@Suite("Onboarding flow")
struct OnboardingFlowTests {
    @Test func goesThroughEveryStepAndFinishes() {
        var flow = OnboardingFlow()
        var seen: [OnboardingFlow.Step] = []
        while !flow.isFinished {
            seen.append(flow.step)
            flow.advance(from: flow.step)
        }
        #expect(seen == [.welcome, .shortcut, .ai, .name, .permissions, .stealth, .done])
    }

    @Test func countsSixSteps() {
        #expect(OnboardingFlow.counted.count == 6)
        #expect(OnboardingFlow(step: .welcome).number == 1)
        #expect(OnboardingFlow(step: .stealth).number == 6)
        #expect(OnboardingFlow(step: .done).number == nil)
    }

    @Test func aSecondPressDoesNotSkipAStep() {
        var flow = OnboardingFlow()
        flow.advance(from: .welcome)
        flow.advance(from: .welcome)
        #expect(flow.step == .shortcut)
        flow.goBack(from: .ai)
        #expect(flow.step == .shortcut)
    }

    @Test func goesBackAndRemembersTheDirection() {
        var flow = OnboardingFlow(step: .ai)
        flow.goBack(from: .ai)
        #expect(flow.step == .shortcut)
        #expect(!flow.isForward)
        flow.advance(from: .shortcut)
        #expect(flow.isForward)
    }

    @Test func thereIsNothingBeforeTheFirstStep() {
        var flow = OnboardingFlow()
        #expect(!flow.canGoBack)
        flow.goBack(from: .welcome)
        #expect(flow.step == .welcome)
    }

    @Test func canBeLeftFromAnyStep() {
        for step in OnboardingFlow.Step.allCases {
            var flow = OnboardingFlow(step: step)
            flow.finish()
            #expect(flow.isFinished)
            #expect(!flow.canGoBack)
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

    @Test func finishingGoesHomeAndIsRemembered() {
        let shared = makeModel()
        shared.notch.send(.open(.onboarding))
        let model = OnboardingModel(shared: shared, progress: .none, step: .done)
        model.advance(from: .done)
        #expect(shared.settings.settings.general.didOnboard)
        #expect(shared.notch.state.route == .home)
        #expect(shared.notch.state.isExpanded)
    }

    @Test func skippingAlsoCountsAsDone() {
        let shared = makeModel()
        let model = OnboardingModel(shared: shared, progress: .none, step: .ai)
        model.skipAll()
        #expect(shared.settings.settings.general.didOnboard)
        #expect(shared.notch.state.route == .home)
    }

    @Test func leavingEarlyIsAskedFirst() {
        let shared = makeModel()
        let model = OnboardingModel(shared: shared, progress: .none, step: .name)
        model.askToSkip()
        #expect(model.isAskingToSkip)
        #expect(!shared.settings.settings.general.didOnboard)
        let last = OnboardingModel(shared: shared, progress: .none, step: .done)
        last.askToSkip()
        #expect(!last.isAskingToSkip)
    }

    @Test func returnBelongsToTheFieldBeingTyped() {
        let model = OnboardingModel(shared: makeModel(), progress: .none, step: .name)
        #expect(!model.isTyping)
        model.isTypingAlias = true
        #expect(model.isTyping)
        #expect(model.mood == .listening)
        model.advance(from: .name)
        #expect(!model.isTyping)
    }

    @Test func everyStepCanBePassedWithoutDoingAnything() {
        let shared = makeModel { $0.backends = [] }
        let model = OnboardingModel(shared: shared, progress: .none)
        for _ in OnboardingFlow.Step.allCases {
            #expect(!model.continueTitle.isEmpty)
            model.advance(from: model.step)
        }
        #expect(shared.settings.settings.general.didOnboard)
    }

    @Test func resumesWhereItStoppedAndForgetsAtTheEnd() {
        let memory = Memory()
        let model = OnboardingModel(shared: makeModel(), progress: memory.progress)
        model.advance(from: .welcome)
        model.advance(from: .shortcut)
        #expect(memory.step == .ai)

        let again = OnboardingModel(shared: makeModel(), progress: memory.progress)
        #expect(again.step == .ai)
        again.skipAll()
        #expect(memory.step == nil)
    }

    @Test func startsOverWhenOpenedAgain() {
        let model = OnboardingModel(shared: makeModel(), progress: .none, step: .permissions)
        model.begin()
        #expect(model.step == .permissions)
        model.skipAll()
        model.begin()
        #expect(model.step == .welcome)
    }

    @Test func neverLeavesThePersonWithoutAWayIn() {
        let shared = makeModel()
        shared.hotkeys.set(nil, for: .toggle)
        OnboardingModel(shared: shared, progress: .none, step: .done).skipAll()
        #expect(shared.hotkeys[.toggle] != nil)
    }

    // MARK: - Shortcut

    @Test func pressingTheShortcutProvesItWorks() async {
        let model = OnboardingModel(shared: makeModel(), progress: .none, step: .shortcut)
        #expect(!model.isStepDone)
        model.pressed()
        #expect(model.didTest && model.isStepDone && model.isPressed)
        #expect(model.mood == .speaking)
        #expect(model.hops == 1)
    }

    @Test func theKeysThatRecordAShortcutAreNotATest() {
        let model = OnboardingModel(shared: makeModel(), progress: .none, step: .shortcut)
        model.recorder(.started)
        model.pressed()
        #expect(!model.didTest)

        let start = ContinuousClock.now
        model.recorder(.saved)
        model.recorder(.stopped)
        model.pressed(at: start)
        #expect(!model.didTest)
        model.pressed(at: start + .seconds(2))
        #expect(model.didTest)
    }

    @Test func aNewShortcutHasToBeTestedAgain() {
        let model = OnboardingModel(shared: makeModel(), progress: .none, step: .shortcut)
        model.pressed()
        model.recorder(.saved)
        #expect(!model.didTest)
    }

    @Test func theFaceFollowsTheRecorder() {
        let model = OnboardingModel(shared: makeModel(), progress: .none, step: .shortcut)
        model.recorder(.started)
        #expect(model.mood == .listening)
        model.recorder(.rejected(.needsModifier))
        #expect(model.mood == .error)
        model.recorder(.stopped)
        #expect(model.mood == .neutral)
    }

    // MARK: - Other steps

    @Test func theFaceLooksAwayWhileAKeyIsTyped() {
        let model = OnboardingModel(shared: makeModel(), progress: .none, step: .ai)
        model.shared.providers.edit(.openAIAPI)
        #expect(model.mood == .sleeping)
        model.shared.providers.draft = "two words"
        _ = model.shared.providers.checkDraft()
        #expect(model.mood == .error)
    }

    @Test func leavingTheStepForgetsAKeyHalfTyped() {
        let model = OnboardingModel(shared: makeModel(), progress: .none, step: .ai)
        model.shared.providers.edit(.openAIAPI)
        model.shared.providers.draft = "secret"
        model.advance(from: .ai)
        #expect(model.shared.providers.draft.isEmpty)
        #expect(model.shared.providers.editing == nil)
    }

    @Test func aNameMadeOfSpacesIsNotAName() {
        let model = OnboardingModel(shared: makeModel(), progress: .none, step: .name)
        model.settings.settings.general.userName = "  "
        #expect(!model.isStepDone)
        model.settings.settings.general.userName = "Bia"
        #expect(model.isStepDone)
    }
}
