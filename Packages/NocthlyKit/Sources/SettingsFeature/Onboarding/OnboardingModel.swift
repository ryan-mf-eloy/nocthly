import Foundation
import NocthlyCore
import NocthlyDesign
import NocthlyShortcuts
import Observation

/// The first run: where the person is, what the face feels and what already worked.
@Observable
final class OnboardingModel {
    typealias Step = OnboardingFlow.Step

    let shared: SettingsModel
    private(set) var flow: OnboardingFlow
    var isAskingToSkip = false

    // The shortcut step.
    private(set) var isRecording = false
    private(set) var isRejected = false
    /// The keys are drawn as pressed.
    private(set) var isPressed = false
    private(set) var didTest = false

    /// Counts good news. The face hops on each one.
    private(set) var hops = 0
    var isTypingName = false
    var isTypingAlias = false

    /// Freezes the recorder, for scenes.
    @ObservationIgnored var recorderPreview: NShortcutRecorder.Preview?
    @ObservationIgnored private let progress: OnboardingProgress
    @ObservationIgnored private var lastSave: ContinuousClock.Instant?
    @ObservationIgnored private var release: Task<Void, Never>?

    /// How long the keys used to record a shortcut are not taken as a test of it.
    static let restAfterSaving: Duration = .milliseconds(400)
    static let pressLength: Duration = .milliseconds(320)

    init(shared: SettingsModel, progress: OnboardingProgress = .standard, step: Step? = nil) {
        self.shared = shared
        self.progress = progress
        flow = OnboardingFlow(step: step ?? progress.load() ?? .welcome)
    }

    var step: Step { flow.step }
    var settings: SettingsStore { shared.settings }
    /// A text field has the keyboard, and Return belongs to it.
    var isTyping: Bool { isTypingName || isTypingAlias || shared.providers.editing != nil }
    var hotkeys: HotkeyStore { shared.hotkeys }

    // MARK: - Moving

    /// The same screen can be opened again from the settings.
    func begin() {
        if flow.isFinished { flow = OnboardingFlow() }
    }

    func advance(from step: Step) {
        flow.advance(from: step)
        if flow.isFinished { leave() } else { moved() }
    }

    func goBack(from step: Step) {
        flow.goBack(from: step)
        moved()
    }

    /// Esc does the same as the visible button, so it does nothing where there is no such button.
    func askToSkip() {
        if step != .done { isAskingToSkip = true }
    }

    func skipAll() {
        flow.finish()
        leave()
    }

    private func moved() {
        progress.save(flow.step)
        shared.providers.edit(nil)
        isTypingName = false
        isTypingAlias = false
        if flow.step == .done { hops += 1 }
    }

    private func leave() {
        progress.save(nil)
        shared.providers.edit(nil)
        // Without it, the only way in would be Finder or Spotlight, and nobody chose that on purpose here.
        if hotkeys[.toggle] == nil { hotkeys.reset(.toggle) }
        settings.settings.general.didOnboard = true
        shared.notch.send(.open(.home))
    }

    // MARK: - Shortcut

    func recorder(_ event: NShortcutRecorder.Event) {
        switch event {
        case .started:
            isRecording = true
            isRejected = false
        case .stopped:
            isRecording = false
            isRejected = false
        case .saved:
            lastSave = .now
            isRejected = false
            didTest = false
        case .removed:
            didTest = false
        case .rejected:
            isRejected = true
        }
    }

    /// While this runs the shortcut does not open or close the panel.
    func rehearse() async { await hotkeys.rehearse(.toggle) { [weak self] in self?.pressed() } }

    func pressed(at now: ContinuousClock.Instant = .now) {
        guard !isRecording else { return }
        if let lastSave, now - lastSave < Self.restAfterSaving { return }
        didTest = true
        isPressed = true
        hops += 1
        release?.cancel()
        release = Task { [weak self] in
            do { try await Task.sleep(for: Self.pressLength) } catch { return }
            self?.isPressed = false
        }
    }

    // MARK: - What worked

    /// Whether the step did what it is there for. Changes the words of the button, never whether it works.
    var isStepDone: Bool {
        switch step {
        case .welcome, .done: true
        case .shortcut: didTest
        case .ai: !shared.providers.ready.isEmpty
        case .name: !settings.settings.general.userName.trimmingCharacters(in: .whitespaces).isEmpty
        case .permissions: shared.permissions.hasAnyGranted
        case .stealth: shared.stealth.didRun || shared.stealth.status == .hidden || shared.stealth.status == .off
        }
    }

    var continueTitle: String {
        switch step {
        case .welcome: L("Começar", "Get started")
        case .done: L("Abrir o Nocthly", "Open Nocthly")
        case _ where isStepDone: L("Continuar", "Continue")
        case .shortcut: L("Seguir sem testar", "Go on without testing")
        case .ai: L("Escolher depois", "Choose later")
        case .name: L("Agora não", "Not now")
        case .permissions: L("Decidir depois", "Decide later")
        case .stealth: L("Pular o teste", "Skip the test")
        }
    }

    func celebrate() { hops += 1 }

    // MARK: - Face

    var mood: NocthlyFace.Mood {
        switch step {
        case .welcome, .done:
            return .neutral
        case .shortcut:
            if isRejected { return .error }
            if isRecording { return .listening }
            return isPressed ? .speaking : .neutral
        case .ai:
            let providers = shared.providers
            if providers.draftProblem != nil { return .error }
            // Looks away while a key is typed.
            if providers.editing != nil { return providers.isSaving ? .thinking : .sleeping }
            return providers.isChecking && providers.ready.isEmpty ? .thinking : .neutral
        case .name:
            return isTypingName || isTypingAlias ? .listening : .neutral
        case .permissions:
            return shared.permissions.requesting == nil ? .neutral : .listening
        case .stealth:
            // Hides with its eyes closed.
            if shared.stealth.isRunning { return .sleeping }
            return shared.stealth.status == .notGuaranteed ? .error : .neutral
        }
    }
}
