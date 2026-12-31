import AppKit
import AssistantFeature
import CaptureFeature
import NocthlyAppViews
import NocthlyCore
import NocthlyDesign
import NocthlyNotch
import NocthlyShortcuts
import NotesFeature
import Observation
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
    let activities: ActivityCenter
    let alerts: AlertCenter
    private var panicTask: Task<Void, Never>?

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
        activities = ActivityCenter(services: services, notch: notch, assistant: assistant, captures: captures)
        alerts = AlertCenter(
            services: services, notch: notch, settings: settings, assistant: assistant, captures: captures,
            certificates: foundation.certificates
        )
        context = ShellContext(
            services: services, notch: notch, settings: settings, certificates: foundation.certificates,
            assistant: assistant, captures: captures, widgetAppView: AppViews.widgetAppView(services: services, notch: notch)
        )
        controller = NotchController(
            model: foundation.notch, settings: foundation.settings, factory: foundation.factory, slots: context.slots
        )
        foundation.currentScreen = { [weak controller] in controller?.screen ?? NSScreen.main }
        foundation.actions.focusPanel = { [weak controller] in controller?.focus() }
        foundation.actions.onScreenshot = { [weak captures] in captures?.beginScreenshot() }
        foundation.actions.onRecording = { [weak captures] in captures?.toggleRecording() }
        stage.onEditorClosed = { [weak captures] in captures?.editorWindowClosed($0) }
    }

    /// Draws a camera housing of this size on screens without one. Only before `start`.
    public var simulatedHousing: CGSize? {
        get { controller.simulatedHousing }
        set { controller.simulatedHousing = newValue }
    }

    public func start() {
        controller.start()
        assistant.start()
        captures.start()
        activities.start()
        alerts.start()
        panicTask = Task { [notch, stage] in
            for await isPanicked in Observations({ notch.state.isPanicked }) where !isPanicked { stage.setEditorsHidden(false) }
        }
        hotkeys.on(.toggle) { [notch] in notch.send(.toggle) }
        hotkeys.on(.panic) { [weak self] in self?.panic() }
        hotkeys.on(.quickNote) { [weak self] in self?.newNote() }
        hotkeys.on(.screenshot) { [foundation] in foundation.actions.beginScreenshot() }
        hotkeys.on(.record) { [foundation] in foundation.actions.beginRecording() }
        if !settings.settings.general.didOnboard { notch.send(.open(.onboarding)) }
        checkHiding()
    }

    public func stop() {
        hotkeys.stop()
        panicTask?.cancel()
        alerts.stop()
        activities.stop()
        captures.stop()
        controller.stop()
    }

    /// Writes what is still only in memory: a recording in course and the last words of a note.
    public func finishWork() async {
        async let recording: Void = captures.prepareToQuit()
        await NotesActions.finishSaving()
        await recording
    }

    // MARK: Entry points

    /// Opens an empty note, ready to type.
    public func newNote() { NotesActions.openQuickNote(in: notch) }

    /// Opens the panel where the person left it, e.g. when they open the app again from the Finder.
    public func open() {
        if case .expanded = notch.state.phase { return }
        notch.send(.toggle)
    }

    /// Everything goes at once, the windows of a capture included.
    private func panic() {
        controller.panic()
        captures.cancel(restoresPanel: false)
        stage.setEditorsHidden(true)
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
