import AppKit
import AssistantFeature
import CaptureFeature
import MeetingsFeature
import NocthlyAppViews
import NocthlyCore
import NocthlyDesign
import NocthlyNotch
import NocthlyShortcuts
import NotesFeature
import SettingsFeature
import SwiftUI

/// The app as the person knows it: the notch with its screens, the shortcuts, the notices and the activities.
public final class Shell {
    public let notch: NotchModel
    public let services: AppServices
    public let settings: SettingsStore

    let context: ShellContext
    let foundation: ShellFoundation
    private let controller: NotchController
    private let hotkeys = HotkeyCenter()
    private let stage: ShellCaptureStage
    private let assistant: AssistantSession
    private let captures: CaptureFlow
    private let guide: PermissionGuide
    let activities: ActivityCenter
    let alerts: AlertCenter
    private var panicTask: Task<Void, Never>?
    private var guideTasks: [Task<Void, Never>] = []
    private var quitsAnyway = false

    /// - Parameter widget: draws a tool result of a stored conversation, the same function the live ones use.
    public init(_ foundation: ShellFoundation, services: AppServices, widget: AssistantSession.WidgetBuilder? = nil) {
        self.foundation = foundation
        self.services = services
        let notch = foundation.notch, settings = foundation.settings
        self.notch = notch
        self.settings = settings
        stage = ShellCaptureStage(factory: foundation.factory) { [weak foundation] in foundation?.currentScreen() }
        assistant = AssistantSession(services: services, notch: notch, settings: settings, widget: widget)
        captures = CaptureFlow(services: services, settings: settings, notch: notch, stage: stage)
        guide = PermissionGuide(
            notch: notch, center: services.permissionCenter, settings: settings, factory: foundation.factory
        ) { [weak foundation] in foundation?.currentScreen() }
        activities = ActivityCenter(services: services, notch: notch, settings: settings, assistant: assistant, captures: captures)
        alerts = AlertCenter(
            services: services, notch: notch, settings: settings, assistant: assistant, captures: captures,
            certificates: foundation.certificates
        )
        context = ShellContext(
            services: services, notch: notch, settings: settings, certificates: foundation.certificates,
            questionRoom: QuestionRoom(notch: notch), assistant: assistant, captures: captures, widgetAppView: AppViews.widgetAppView(services: services, notch: notch),
            askToQuit: { [weak alerts] in alerts?.askToQuit() }
        )
        controller = NotchController(
            model: foundation.notch, settings: foundation.settings, factory: foundation.factory, slots: context.slots
        )
        foundation.currentScreen = { [weak controller] in controller?.screen ?? NSScreen.main }
        foundation.actions.willActivate = { [weak controller] in controller?.willActivate() }
        foundation.actions.didDeactivate = { [weak controller] in controller?.didDeactivate(takingKeyboard: $0) }
        foundation.actions.onScreenshot = { [weak captures] in captures?.beginScreenshot() }
        foundation.actions.onRecording = { [weak captures] in captures?.toggleRecording() }
        stage.onEditorClosed = { [weak captures] in captures?.editorWindowClosed($0) }
        alerts.onReviewEditors = { [weak stage, weak captures] in
            stage?.bringEditorsToFront()
            captures?.reviewDrafts()
        }
        alerts.onQuitAnyway = { [weak self] in
            self?.quitsAnyway = true
            self?.foundation.actions.quit()
        }
    }

    /// Draws a camera housing of this size on screens without one. Only before `start`.
    public var simulatedHousing: CGSize? {
        get { controller.simulatedHousing }
        set { controller.simulatedHousing = newValue }
    }

    /// How two fingers over the closed notch are noticed now. For the measurements.
    public var pullWatch: [String] { controller.pullWatch }

    public func start() {
        services.projectDesk.start(remembering: settings)
        controller.start()
        assistant.start()
        captures.start()
        activities.start()
        alerts.start()
        panicTask = follow({ [notch] in notch.state.isPanicked }) { [stage] in if !$0 { stage.setHidden(false) } }
        hotkeys.on(.toggle) { [weak self] in self?.toggle() }
        hotkeys.on(.panic) { [weak self] in self?.panic() }
        hotkeys.on(.ask) { [weak self] in self?.write() }
        hotkeys.on(.quickNote) { [weak self] in self?.newNote() }
        hotkeys.on(.clipboard) { [weak self] in self?.openClipboard() }
        hotkeys.on(.player) { [weak self] in self?.openPlayer() }
        hotkeys.on(.screenshot) { [foundation] in foundation.actions.beginScreenshot() }
        hotkeys.on(.record) { [foundation] in foundation.actions.beginRecording() }
        startGuide()
        if let route = Self.firstScreen(didOnboard: settings.settings.general.didOnboard, returning: guide.takeReturn()) {
            notch.send(.open(route))
        } else {
            notch.greet()
        }
    }

    /// - Parameter returning: where the person was when macOS closed the app to give it the screen. They may have ended the
    ///   first run after that, and then it does not come back.
    static func firstScreen(didOnboard: Bool, returning: NotchRoute?) -> NotchRoute? {
        guard didOnboard else { return .onboarding }
        return returning == .onboarding ? nil : returning
    }

    private func startGuide() {
        let center = services.permissionCenter
        guideTasks = [
            follow({ GuideStage(center) }) { [guide] in guide.update($0) },
            // At launch, and again as soon as the screen can be seen.
            follow({ center.phase(of: .screenRecording).isGranted }) { [weak self] _ in self?.checkHiding() },
        ]
    }

    public func stop() {
        hotkeys.stop()
        panicTask?.cancel()
        for task in guideTasks { task.cancel() }
        guide.vanish()
        alerts.stop()
        activities.stop()
        captures.stop()
        controller.stop()
    }

    /// Whether the app may quit now. With annotations that were not saved it may not: a notice asks the person, and
    /// their yes comes back as another request to quit.
    public func mayQuit() -> Bool {
        if quitsAnyway || captures.unsavedEditors == 0 { return true }
        alerts.askToQuit()
        return false
    }

    /// Writes what is still only in memory: a recording in course, the last words of a note or of a text in the settings, and what was
    /// just deleted.
    public func finishWork() async {
        async let recording: Void = captures.prepareToQuit()
        async let deletions: Void = MeetingsDesk.shared.finishWork()
        await NotesActions.finishSaving()
        await SettingsActions.finishSaving()
        await recording
        await deletions
    }

    // MARK: Entry points

    /// Opens an empty note, ready to type.
    public func newNote() {
        leaveSelection()
        NotesActions.openQuickNote(in: notch)
    }

    /// Opens the line to ask something in, ready to type: in the conversation, if one is open.
    public func write() {
        leaveSelection()
        if case .expanded(.assistant(let conversation)) = notch.state.phase {
            notch.write(in: .assistant(conversation: conversation))
        } else {
            notch.write(in: .home)
        }
    }

    /// Opens what was copied, ready to look for something in it.
    func openClipboard() {
        leaveSelection()
        notch.write(in: .clipboard)
    }

    func openPlayer() {
        leaveSelection()
        notch.send(.open(.player))
    }

    /// Opens the panel where the person left it, e.g. when they open the app again from the Finder.
    public func open() {
        if case .expanded = notch.state.phase { return }
        toggle()
    }

    /// Opens the assistant and sends it a question.
    public func ask(_ question: String) {
        leaveSelection()
        services.handoff.ask(AssistantDraft(text: question, sendsNow: true), in: notch)
    }

    private func toggle() {
        leaveSelection()
        notch.send(.toggle)
    }

    /// The panel would open below the overlay of a capture, and take the keyboard from it.
    private func leaveSelection() {
        if captures.phase == .preparing || captures.phase == .choosing { captures.cancel(restoresPanel: false) }
    }

    /// Everything goes at once, the windows of a capture included.
    private func panic() {
        controller.panic()
        guide.vanish()
        captures.cancel(restoresPanel: false)
        stage.setHidden(true)
        foundation.actions.closePicker()
    }

    /// Repeats the self-test after an update of macOS, when it needs no new permission.
    private func checkHiding() {
        guard foundation.probe.needsRun else { return }
        Task { [foundation, notch] in
            // Not in the way of the launch.
            try? await Task.sleep(for: .seconds(3))
            guard case .notGuaranteed = await foundation.probe.run() else { return }
            notch.send(.show(Peek(
                symbol: "eye", title: L("A ocultação não é garantida", "Hiding is not guaranteed"),
                message: L(
                    "Este macOS mostra o Nocthly em capturas de tela.", "This macOS shows Nocthly in screen captures."
                ),
                route: .settings(.privacy), duration: 12
            )))
        }
    }
}
