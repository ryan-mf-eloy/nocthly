import Foundation
import NocthlyCore
import NocthlyDesign
import NocthlyShortcuts
import Observation

/// What the app can do once macOS allows it, each with everything it needs.
nonisolated enum Ability: String, CaseIterable, Identifiable, Sendable {
    case hear, see, day

    var id: String { rawValue }

    var kinds: [PermissionKind] {
        switch self {
        case .hear: [.microphone, .systemAudio]
        case .see: [.screenRecording]
        case .day: [.calendar]
        }
    }

    var name: String {
        switch self {
        case .hear: L("Ouvir reuniões", "Hear meetings")
        case .see: L("Ver sua tela", "See your screen")
        case .day: L("Saber sua agenda", "Know your day")
        }
    }
}

/// The first run: where the person is and what already worked.
@Observable
final class OnboardingModel {
    typealias Step = OnboardingFlow.Step

    let shared: SettingsModel
    let ai: OnboardingAI
    private(set) var flow: OnboardingFlow

    // The shortcut step.
    private(set) var isRecording = false
    private(set) var shortcutProblem: ShortcutProblem?
    /// The whole shortcut was pressed.
    private(set) var isPressed = false
    var isPointingAtKeys = false
    /// Counts good news. The face hops on each one.
    private(set) var hops = 0

    /// Freezes the keys, for scenes.
    @ObservationIgnored var keysPreview: (recording: NShortcutRecorder.Preview?, held: Set<String>) = (nil, [])
    @ObservationIgnored private let progress: OnboardingProgress
    @ObservationIgnored private let accountName: String
    @ObservationIgnored private var lastSave: ContinuousClock.Instant?
    @ObservationIgnored private var leaving: Task<Void, Never>?

    /// How long the keys used to record a shortcut are not taken for the person calling.
    static let restAfterSaving: Duration = .milliseconds(400)
    /// Long enough to see the keys down and the face hop.
    static let applause: Duration = .milliseconds(650)

    init(shared: SettingsModel, progress: OnboardingProgress = .standard, step: Step? = nil, accountName: String = NSFullUserName()) {
        self.shared = shared
        self.progress = progress
        self.accountName = accountName
        ai = OnboardingAI(backends: shared.services.backends, secrets: shared.services.secrets, settings: shared.settings)
        flow = OnboardingFlow(step: step ?? progress.load() ?? .shortcut)
    }

    var step: Step { flow.step }
    var hotkeys: HotkeyStore { shared.hotkeys }
    var permissions: PermissionCenter { shared.services.permissionCenter }

    // MARK: - Moving

    /// The same screen can be opened again from the settings.
    func begin() {
        if flow.isFinished { flow = OnboardingFlow() }
        // The Mac already knows how the person is called, which is what meetings listen for.
        let name = accountName.trimmingCharacters(in: .whitespaces)
        if shared.settings.settings.general.userName.isEmpty, !name.isEmpty { shared.settings.settings.general.userName = name }
    }

    func advance(from step: Step) {
        flow.advance(from: step)
        if flow.isFinished { leave() } else { moved() }
    }

    /// The button and Esc. A key being asked for is closed first.
    /// - Returns: whether there was somewhere to go.
    @discardableResult
    func goBack() -> Bool {
        if step == .ai, ai.opened != nil {
            ai.closeKey()
            return true
        }
        guard flow.canGoBack else { return false }
        flow.goBack()
        moved()
        return true
    }

    func skip() {
        flow.finish()
        leave()
    }

    private func moved() {
        leaving?.cancel()
        isPressed = false
        isPointingAtKeys = false
        ai.closeKey()
        progress.save(flow.step)
    }

    /// The panel folds into the notch, and the face looks out to say where it went.
    private func leave() {
        leaving?.cancel()
        progress.save(nil)
        ai.closeKey()
        // Without it, the only way in would be Finder or Spotlight, and nobody chose that on purpose here.
        if hotkeys[.toggle] == nil { hotkeys.reset(.toggle) }
        shared.settings.settings.general.didOnboard = true
        // Not only closed, or the shortcut would open the first run again.
        shared.notch.send(.leave)
        shared.notch.greet()
    }

    // MARK: - The one button

    var actionTitle: String {
        switch step {
        case .shortcut: L("Continuar", "Continue")
        case .ai:
            switch ai.best {
            case .mac: L("Usar este Mac", "Use this Mac")
            case let maker?: L("Usar o \(maker.name)", "Use \(maker.name)")
            case nil: L("Continuar", "Continue")
            }
        case .abilities: L("Começar", "Start")
        }
    }

    /// White only where the click does what the step is about.
    var isActionPrimary: Bool {
        switch step {
        case .shortcut: false
        case .ai: ai.best != nil
        case .abilities: true
        }
    }

    func act(on step: Step) {
        guard step == self.step else { return }
        if step == .ai { ai.use() }
        advance(from: step)
    }

    // MARK: - Shortcut

    func recorder(_ event: NShortcutRecorder.Event) {
        switch event {
        case .started:
            leaving?.cancel()
            isRecording = true
            shortcutProblem = nil
        case .stopped:
            isRecording = false
            shortcutProblem = nil
        case .saved:
            lastSave = .now
            shortcutProblem = nil
        case .removed:
            // Here it is the way in, so there is always one.
            hotkeys.reset(.toggle)
        case .rejected(let problem):
            shortcutProblem = problem
        }
    }

    /// While this runs the shortcut does not open or close the panel.
    func rehearse() async { await hotkeys.rehearse(.toggle) { [weak self] in self?.pressed() } }

    /// - Parameter goesOn: `false` stops at the applause, for a scene.
    func pressed(at now: ContinuousClock.Instant = .now, goesOn: Bool = true) {
        guard step == .shortcut, !isRecording, !isPressed else { return }
        if let lastSave, now - lastSave < Self.restAfterSaving { return }
        isPressed = true
        hops += 1
        guard goesOn else { return }
        leaving = Task { [weak self] in
            do { try await Task.sleep(for: Self.applause) } catch { return }
            self?.advance(from: .shortcut)
        }
    }

    var shortcutCaption: String {
        if let shortcutProblem { return shortcutProblem.message }
        if isRecording { return L("Aperte as teclas novas.", "Press the new keys.") }
        if isPressed { return L("Isso.", "That's it.") }
        return isPointingAtKeys ? L("Clique para trocar.", "Click to change.") : L("Aperte para me chamar.", "Press to call me.")
    }

    var mood: NocthlyFace.Mood {
        if shortcutProblem != nil { return .error }
        return isRecording ? .listening : .neutral
    }

    // MARK: - Abilities

    /// The panel folds away while macOS asks, and comes back here.
    func allow(_ ability: Ability) {
        let center = permissions
        Task { await center.ask(ability.kinds) }
    }
}
