import AppKit
import Foundation
import NocthlyCapture
import NocthlyCore
import Observation
import SwiftUI

/// Runs an interactive capture from start to end: permission, overlays, picture or video, file, history,
/// clipboard, editor and notice.
///
/// The app shell creates one, calls `start()` at launch and keeps it for the whole session. Screens find it in the
/// environment to follow the recording and to choose the mode; without it they use `SystemActions`.
@Observable
public final class CaptureFlow {
    public nonisolated enum Phase: Hashable, Sendable {
        case idle
        /// Asking for permission and listing the windows.
        case preparing
        /// The overlays are on screen.
        case choosing
        case countdown
        case capturing
    }

    /// What the flow cannot do by itself in a test.
    struct Dependencies {
        var pause: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
        var copyFiles: (([URL]) -> Void)?
        var clipboard = CaptureClipboard.shared
        var defaults: UserDefaults = .standard
        var files: CaptureFiles?
        var drafts = CaptureDrafts.shared
        /// How loud the microphone is, for the strip. Without it the strip shows no level.
        var microphone: (() -> AsyncStream<Float>)?
    }

    /// Where the panel was before it made room for the capture.
    private struct PanelMemory {
        var route: NotchRoute
        var isPinned: Bool
    }

    public private(set) var phase: Phase = .idle
    public private(set) var recording: RecordingState = .idle
    /// A recording is being finished: joined, saved and added to the history.
    public var isFinishingRecording: Bool { isStopping || recording == .finishing }
    private var isStopping = false
    private(set) var picker: RegionPickerModel?
    /// Open editor windows by capture.
    private(set) var editors: [UUID: AnnotationEditorModel] = [:]

    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let notch: NotchModel
    @ObservationIgnored private let stage: any CaptureStage
    @ObservationIgnored private let dependencies: Dependencies
    @ObservationIgnored private let copier: CaptureCopier
    @ObservationIgnored private let memory: EditorMemory
    @ObservationIgnored private var listeners: [Task<Void, Never>] = []
    @ObservationIgnored private var screenObserver: (any NSObjectProtocol)?
    /// Identifies the capture in course. Work that comes back after it changed has nothing to do any more.
    @ObservationIgnored private var session: UUID?
    @ObservationIgnored private var work: Task<Void, Never>?
    /// What macOS did not allow. It goes on by itself once it is allowed.
    @ObservationIgnored private var refused: (purpose: CapturePurpose, mode: CaptureMode)?
    /// macOS asked for the permission even for what was chosen in its own picker, so the picker is no way around it here.
    @ObservationIgnored private var isPickerRefused = false
    @ObservationIgnored private var stopping: Task<Void, Never>?
    @ObservationIgnored private var panel: PanelMemory?
    @ObservationIgnored private var recordingStart: Date?
    @ObservationIgnored private var lastTarget: CaptureTarget?
    /// The folder chosen for captures did not take the recording, and the general one did.
    @ObservationIgnored private var recordsElsewhere = false
    /// A recording that ends by itself can be reported twice: by the interruption and by the answer to a stop.
    @ObservationIgnored private var finishedRecordings: Set<UUID> = []
    /// The captures behind the latest notices.
    @ObservationIgnored private var subjects: [(peek: UUID, item: CaptureItem)] = []

    public convenience init(services: AppServices, settings: SettingsStore, notch: NotchModel, stage: any CaptureStage) {
        self.init(services: services, settings: settings, notch: notch, stage: stage, dependencies: Dependencies(microphone: { MicrophoneMeter.levels() }))
    }

    init(services: AppServices, settings: SettingsStore, notch: NotchModel, stage: any CaptureStage, dependencies: Dependencies) {
        self.services = services
        self.settings = settings
        self.notch = notch
        self.stage = stage
        self.dependencies = dependencies
        var copier = CaptureCopier(system: services.system, clipboard: dependencies.clipboard)
        if let copyFiles = dependencies.copyFiles { copier.copyFiles = copyFiles }
        self.copier = copier
        memory = EditorMemory(defaults: dependencies.defaults)
    }

    // MARK: Life

    /// Follows the recorder and the displays, and saves what a crash left of a recording. Call it once at launch.
    public func start() {
        guard listeners.isEmpty else { return }
        let states = services.capture.recordingState()
        listeners.append(Task { [weak self] in
            for await state in states { self?.recordingChanged(to: state) }
        })
        if let detailed {
            let interruptions = detailed.recordingInterruptions()
            listeners.append(Task { [weak self] in
                for await interruption in interruptions { await self?.recordingInterrupted(interruption) }
            })
            let capture = settings.settings.capture
            listeners.append(Task { [weak self] in
                let items = await detailed.recoverRecordings(settings: capture)
                for item in items { _ = await self?.add(item) }
                if let last = items.last { self?.show(CapturePeeks.recovered(last), about: last) }
            })
        }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.displaysChanged() }
        }
    }

    public func stop() {
        listeners.forEach { $0.cancel() }
        listeners = []
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        cancel(restoresPanel: false)
    }

    /// Saves a recording in course. Await it before the app terminates, or the file is lost.
    public func prepareToQuit() async {
        cancel(restoresPanel: false)
        detailed?.hurry()
        // Also one that is ending by itself and has not reached the history yet.
        if isRecording { finishRecording() }
        await stopping?.value
    }

    /// For `NotchModel.activities`: the shell merges it with the other activities.
    public var activity: LiveActivity? {
        switch recording {
        case .idle: nil
        case .recording(let start): .recording(startedAt: start)
        case .finishing: recordingStart.map(LiveActivity.recording)
        }
    }

    public var isRecording: Bool { recording != .idle }

    /// Captures with changes that are not in their files: in an open window, in the panel, or left in a draft.
    public var unsavedEditors: Int {
        dependencies.drafts.unsaved.subtracting(editors.keys).count + editors.values.count(where: \.isDirty)
    }

    // MARK: Starting

    /// Opens the overlay for a screenshot. While it is already open for one, closes it.
    public func beginScreenshot(_ mode: CaptureMode = .area) { begin(.screenshot, mode) }

    /// Opens the overlay for a recording. Does nothing while another one runs.
    public func beginRecording(_ mode: CaptureMode = .area) { begin(.recording, mode) }

    /// For the shortcut and `SystemActions.beginRecording()`: stops the recording in course, or starts one.
    public func toggleRecording(_ mode: CaptureMode = .area) {
        if isRecording { stopRecording() } else { beginRecording(mode) }
    }

    private func begin(_ purpose: CapturePurpose, _ mode: CaptureMode) {
        switch phase {
        case .idle: break
        case .choosing where picker?.purpose != purpose:
            picker?.choose(purpose)
            return
        case .preparing, .choosing: return cancel()
        case .countdown, .capturing: return
        }
        guard purpose == .screenshot || !isRecording else { return }
        let session = UUID()
        self.session = session
        phase = .preparing
        work = Task { [weak self] in await self?.prepare(purpose, mode, session: session) }
    }

    private func prepare(_ purpose: CapturePurpose, _ mode: CaptureMode, session: UUID) async {
        let permission = await services.permissions.status(of: .screenRecording)
        guard self.session == session else { return }
        if permission == .denied || permission == .notDetermined { return explainScreenPermission(purpose, mode) }
        hidePanel()
        var windows: [CapturableWindow] = []
        do {
            windows = try await services.capture.windows()
        } catch CaptureError.screenPermissionDenied {
            guard self.session == session else { return }
            return explainScreenPermission(purpose, mode)
        } catch {
            // An area or a whole display can still be captured without the list.
        }
        guard self.session == session else { return }
        showPicker(purpose, mode, windows: windows)
    }

    private func explainScreenPermission(_ purpose: CapturePurpose, _ mode: CaptureMode) {
        finishSession()
        refused = (purpose, mode)
        panel = nil
        notch.send(.close)
        notch.send(.show(CapturePeeks.screenPermission(canPick: detailed != nil && !isPickerRefused)))
    }

    private func showPicker(_ purpose: CapturePurpose, _ mode: CaptureMode, windows: [CapturableWindow]) {
        let displays = stage.displays
        guard !displays.isEmpty else {
            finishSession()
            restorePanel()
            return notch.send(.show(CapturePeeks.notCaptured(CaptureError.displayUnavailable)))
        }
        let picker = RegionPickerModel(
            displays: displays, windows: windows, mode: mode, purpose: purpose, pointer: stage.pointer,
            canRecord: !isRecording, settings: settings, defaults: dependencies.defaults, microphone: dependencies.microphone
        )
        picker.onConfirm = { [weak self] in self?.confirmed($0) }
        picker.onCancel = { [weak self] in self?.cancel() }
        self.picker = picker
        phase = .choosing
        let reducesMotion = settings.settings.appearance.reducesMotion
        stage.showOverlays { display in
            AnyView(RegionPickerView(model: picker, display: display).nocthlyEnvironment(reducesMotion: reducesMotion))
        }
        loadStills(for: picker)
    }

    /// The overlay is usable at once; the magnifier joins when the pictures arrive.
    private func loadStills(for picker: RegionPickerModel) {
        guard let detailed else { return }
        for display in picker.displays {
            Task { [weak picker] in
                guard let still = try? await detailed.still(.display(id: display.id), showsCursor: false) else { return }
                picker?.showStill(still, of: display.id)
            }
        }
    }

    /// Ends the selection or the countdown. A capture that is already being taken goes on.
    /// - Parameter restoresPanel: false for the panic shortcut, which hides everything.
    public func cancel(restoresPanel: Bool = true) {
        if !restoresPanel { panel = nil }
        switch phase {
        case .idle, .capturing: return
        case .preparing, .choosing, .countdown: break
        }
        work?.cancel()
        finishSession()
        restorePanel()
    }

    /// Does not cancel `work`, which may be the one calling and still have to save what it captured.
    private func finishSession() {
        session = nil
        work = nil
        phase = .idle
        if picker != nil { stage.hideOverlays() }
        picker = nil
    }

    /// Overlays are cut for the displays that existed when they opened.
    func displaysChanged() {
        guard let picker, stage.displays != picker.displays else { return }
        switch phase {
        case .choosing:
            finishSession()
            begin(picker.purpose, picker.mode)
        case .countdown: cancel()
        case .idle, .preparing, .capturing: break
        }
    }

    // MARK: Panel

    private func hidePanel() {
        guard notch.state.isExpanded else { return }
        panel = PanelMemory(route: notch.state.route, isPinned: notch.isPinned)
        notch.send(.close)
    }

    private func restorePanel() {
        // Another capture began while this one was being kept. The panel waits for that one now.
        guard session == nil, let panel else { return }
        self.panel = nil
        // The person may have opened it meanwhile, somewhere else.
        guard !notch.state.isExpanded else { return }
        notch.send(.open(panel.route))
        notch.isPinned = panel.isPinned
    }

    // MARK: Taking

    private func confirmed(_ target: CaptureTarget) {
        guard phase == .choosing, let picker, let session else { return }
        // Next time it comes first.
        CaptureStart(picker.purpose, picker.mode).remember(in: dependencies.defaults)
        picker.learn()
        switch picker.purpose {
        case .screenshot:
            phase = .capturing
            work = Task { [weak self] in await self?.takeScreenshot(of: target, picker: picker) }
        case .recording:
            phase = picker.countsDown ? .countdown : .capturing
            work = Task { [weak self] in await self?.record(target, picker: picker, session: session) }
        }
    }

    private func takeScreenshot(of target: CaptureTarget, picker: RegionPickerModel) async {
        picker.flash(target)
        async let taken = still(target)
        await dependencies.pause(.milliseconds(200))
        // The overlay covers the whole Mac. macOS may take its time with the picture, and nobody can wait under it.
        stage.hideOverlays()
        do {
            let image = try await taken
            finishSession()
            await keep(image)
        } catch {
            finishSession()
            if case CaptureError.screenPermissionDenied = error { return explainScreenPermission(picker.purpose, picker.mode) }
            restorePanel()
            notch.send(.show(CapturePeeks.notCaptured(error)))
        }
    }

    // MARK: The picker of macOS

    /// A capture without the permission: what the person points at in the window of macOS is what they allow.
    private func pickWithSystem(isWarned: Bool) {
        guard phase == .idle, let detailed, let purpose = refused?.purpose, purpose == .screenshot || !isRecording else { return }
        let session = UUID()
        self.session = session
        phase = .preparing
        work = Task { [weak self, services] in
            if !isWarned, await services.meetingControl.isInCall() {
                guard let self, self.session == session else { return }
                finishSession()
                return notch.send(.show(CapturePeeks.systemPickerShows()))
            }
            let picked: Result<CaptureTarget?, any Error>
            do { picked = .success(try await detailed.pickWithSystem()) } catch { picked = .failure(error) }
            await self?.picked(picked, for: purpose, session: session)
        }
    }

    private func picked(_ result: Result<CaptureTarget?, any Error>, for purpose: CapturePurpose, session: UUID) async {
        guard self.session == session else { return }
        do {
            guard let target = try result.get() else { return finishSession() }
            phase = .capturing
            // The picker takes a moment to leave the screen.
            await dependencies.pause(.milliseconds(400))
            switch purpose {
            case .screenshot:
                let image = try await still(target)
                finishSession()
                await keep(image)
            case .recording:
                await startRecording(target, isPicked: true)
                finishSession()
            }
        } catch CaptureError.screenPermissionDenied {
            isPickerRefused = true
            explainScreenPermission(purpose, .window)
        } catch {
            finishSession()
            notch.send(.show(CapturePeeks.notCaptured(error)))
        }
    }

    private func still(_ target: CaptureTarget) async throws -> CapturedImage {
        let showsCursor = settings.settings.capture.showsCursorInScreenshots
        if let detailed { return try await detailed.still(target, showsCursor: showsCursor) }
        return try await CaptureStore.decode(services.capture.screenshot(target, showsCursor: showsCursor))
    }

    /// Saves first: whatever fails next, the picture is safe.
    private func keep(_ image: CapturedImage) async {
        let capture = settings.settings.capture
        let saved: CaptureStore.Saved
        do {
            saved = try await CaptureStore.save(image, settings: capture, files: files)
        } catch {
            let png = try? await CaptureStore.png(image)
            if let png { services.system.copyImageToClipboard(png) }
            restorePanel()
            return notch.send(.show(CapturePeeks.notSaved(error, isOnClipboard: png != nil)))
        }
        let item = saved.item
        // Taken before the editor opens: from then on the person may change the file at any moment.
        let stamp = await CaptureStore.stamp(of: item.fileURL)
        let clipboard = dependencies.clipboard.change
        try? await services.captures.save(item)
        if capture.opensEditor { openEditor(item, image: image) }

        let png = try? await CaptureStore.png(image)
        if let png {
            // Something copied meanwhile, such as the edited image, is newer than this.
            if capture.copiesToClipboard, dependencies.clipboard.change == clipboard { copier.copy(png, of: item.id) }
            recognizeText(in: png, of: item, stamp: stamp)
        }
        if saved.isElsewhere {
            if capture.opensEditor { panel = nil } else { restorePanel() }
            show(CapturePeeks.savedElsewhere(item), about: item)
        } else if capture.opensEditor {
            panel = nil
        } else {
            restorePanel()
            // The library shows the new picture by itself.
            guard !isLibraryOpen else { return }
            show(CapturePeeks.screenshot(item, isOnClipboard: capture.copiesToClipboard && png != nil), about: item)
        }
    }

    private var isLibraryOpen: Bool { notch.state.isExpanded && notch.state.route.tab == .captures }

    /// Makes the capture findable by its words. Skipped when the file changed meanwhile: the text could be
    /// something the person has just hidden with a blur.
    private func recognizeText(in png: Data, of item: CaptureItem, stamp: Date?) {
        let services = services
        Task(priority: .utility) {
            guard let text = try? await services.capture.recognizeText(in: png), !text.isEmpty,
                  var current = try? await services.captures.captures(limit: 100).first(where: { $0.id == item.id }),
                  current.recognizedText.isEmpty, await CaptureStore.stamp(of: item.fileURL) == stamp
            else { return }
            current.recognizedText = text
            try? await services.captures.save(current)
        }
    }

    // MARK: Recording

    private func record(_ target: CaptureTarget, picker: RegionPickerModel, session: UUID) async {
        if picker.countsDown {
            for second in stride(from: 3, through: 1, by: -1) {
                picker.count(second, target: target)
                await dependencies.pause(.seconds(1))
                guard self.session == session else { return }
            }
            phase = .capturing
        }
        stage.hideOverlays()
        self.picker = nil
        // The panel stays closed: it would only be in the way of what is being shown.
        panel = nil
        await startRecording(target)
        finishSession()
    }

    private func startRecording(_ target: CaptureTarget, isPicked: Bool = false) async {
        lastTarget = target
        recordsElsewhere = false
        var capture = settings.settings.capture
        do {
            do {
                try await services.capture.startRecording(target, settings: capture)
            } catch CaptureError.folderUnavailable where capture.folder != nil {
                // The same as for a still: what is on screen now cannot be recorded later.
                capture.folder = nil
                try await services.capture.startRecording(target, settings: capture)
                recordsElsewhere = true
            }
        } catch CaptureError.microphonePermissionDenied {
            refused = (.recording, target.mode)
            notch.send(.show(CapturePeeks.microphonePermission()))
        } catch CaptureError.screenPermissionDenied {
            if isPicked { isPickerRefused = true }
            explainScreenPermission(.recording, target.mode)
        } catch {
            notch.send(.show(CapturePeeks.notRecorded(error)))
        }
    }

    private func recordWithoutMicrophone() {
        guard phase == .idle, !isRecording, let lastTarget else { return }
        settings.settings.capture.recordsMicrophone = false
        phase = .capturing
        work = Task { [weak self] in
            await self?.startRecording(lastTarget)
            self?.finishSession()
        }
    }

    public func stopRecording() {
        guard case .recording = recording else { return }
        finishRecording()
    }

    private func finishRecording() {
        guard stopping == nil else { return }
        isStopping = true
        stopping = Task { [weak self] in
            await self?.saveRecording()
            self?.stopping = nil
            self?.isStopping = false
        }
    }

    private func saveRecording() async {
        do {
            let item = try await services.capture.stopRecording()
            guard await add(item) else { return }
            if recordsElsewhere || isElsewhere(item) { return show(CapturePeeks.savedElsewhere(item), about: item) }
            // The history on screen shows the new video by itself.
            guard !isLibraryOpen else { return }
            show(CapturePeeks.recording(item), about: item)
        } catch CaptureError.notRecording {
            // It ended by itself a moment before, and the interruption tells about it.
        } catch {
            notch.send(.show(CapturePeeks.recordingNotSaved(error)))
        }
    }

    /// The folder chosen for captures went away while it was being recorded.
    private func isElsewhere(_ item: CaptureItem) -> Bool {
        guard let folder = settings.settings.capture.folder else { return false }
        return item.fileURL.deletingLastPathComponent().standardizedFileURL.path != folder.standardizedFileURL.path
    }

    private func recordingInterrupted(_ interruption: RecordingInterruption) async {
        guard let item = interruption.item else { return notch.send(.show(CapturePeeks.interrupted(interruption))) }
        guard await add(item) else { return }
        show(CapturePeeks.interrupted(interruption), about: item)
    }

    /// - Returns: false when the recording was already there.
    private func add(_ item: CaptureItem) async -> Bool {
        guard finishedRecordings.insert(item.id).inserted else { return false }
        try? await services.captures.save(item)
        return true
    }

    private func recordingChanged(to state: RecordingState) {
        if case .recording(let start) = state { recordingStart = start }
        recording = state
    }

    // MARK: Editor

    /// Opens a capture in its own window, or brings that window to the front.
    public func openEditor(for item: CaptureItem) { openEditor(item, image: nil) }

    /// The capture is open in a window. A second editor would undo what this one does.
    func isEditing(_ id: UUID) -> Bool { editors[id] != nil }

    private func openEditor(_ item: CaptureItem, image: CapturedImage?) {
        let model = editors[item.id] ?? AnnotationEditorModel(
            item: item, image: image, services: services, settings: settings, notch: notch, drafts: dependencies.drafts, memory: memory,
            copier: copier
        )
        model.onClose = { [weak self] in self?.closeEditor(item.id) }
        model.onDone = { [weak self, weak model] in
            self?.closeEditor(item.id)
            // The person is back in their app, and sees that the image is ready to be pasted.
            if let item = model?.item { self?.show(CapturePeeks.edited(item), about: item) }
        }
        editors[item.id] = model
        let points = CGSize(
            width: CGFloat(item.pixelWidth) / (image?.scale ?? 2), height: CGFloat(item.pixelHeight) / (image?.scale ?? 2)
        )
        stage.openEditor(CaptureEditorWindow(
            id: item.id,
            title: CaptureText.moment(item.createdAt),
            size: EditorMetrics.windowSize(forImage: points),
            minSize: EditorMetrics.minimumWindow,
            content: AnyView(
                AnnotationEditorView(model: model, placement: .window)
                    .nocthlyEnvironment(reducesMotion: settings.settings.appearance.reducesMotion)
            )
        ))
    }

    /// Shows the changes left behind in the panel, before the app quits and they are lost. The library marks them.
    public func reviewDrafts() {
        let waiting = dependencies.drafts.unsaved.subtracting(editors.keys)
        guard let first = waiting.first else { return }
        notch.send(.open(.captures(capture: waiting.count == 1 ? first : nil)))
    }

    private func closeEditor(_ id: UUID) {
        // Nothing is left to keep at this point, and a draft from before this window would come back.
        editors.removeValue(forKey: id)?.keepDraft()
        stage.closeEditor(id)
    }

    /// The person closed the window without going through the editor. Unsaved changes wait in memory until the
    /// capture is opened again.
    public func editorWindowClosed(_ id: UUID) {
        editors.removeValue(forKey: id)?.keepDraft()
    }

    // MARK: Notices

    private func show(_ peek: Peek, about item: CaptureItem) {
        subjects.append((peek.id, item))
        if subjects.count > 8 { subjects.removeFirst() }
        notch.send(.show(peek))
    }

    /// Handles the buttons of this flow's notices. Call it from `NotchModel.onPeekAction`.
    /// - Returns: false when the notice belongs to someone else.
    @discardableResult
    public func perform(_ action: Peek.Action, on peek: Peek) -> Bool {
        guard let id = CapturePeeks.ActionID(rawValue: action.id) else { return false }
        switch id {
        case .open, .copy, .text, .ask, .reveal:
            if let item = subjects.last(where: { $0.peek == peek.id })?.item {
                perform(id, about: item)
            } else if case .captures(let capture?) = peek.route {
                // The screen of a video shows notices too, once the panel is closed.
                Task { [weak self, services] in
                    let captures = try? await services.captures.captures(limit: CaptureHistoryModel.limit)
                    if let item = captures?.first(where: { $0.id == capture }) { self?.perform(id, about: item) }
                }
            }
        case .allowScreen: allow(.screenRecording)
        case .allowMicrophone: allow(.microphone)
        case .recordWithoutMicrophone: recordWithoutMicrophone()
        case .pickWithSystem: pickWithSystem(isWarned: false)
        case .pickWithSystemAnyway: pickWithSystem(isWarned: true)
        }
        return true
    }

    private func perform(_ action: CapturePeeks.ActionID, about item: CaptureItem) {
        switch action {
        case .open:
            if item.kind == .screenshot { openEditor(for: item) } else { notch.send(.open(.captures(capture: item.id))) }
        case .copy:
            Task { [notch, copier] in
                do { try await copier.copy(item) } catch { notch.send(.show(CapturePeeks.notCopied(error))) }
            }
        case .text: Task { await copyText(of: item) }
        case .ask: Task { await askAssistant(about: item) }
        case .reveal: services.system.revealInFinder(item.fileURL)
        case .allowScreen, .allowMicrophone, .recordWithoutMicrophone, .pickWithSystem, .pickWithSystemAnyway: break
        }
    }

    /// Asks for what was missing, and goes on with the capture. The selection opens again, so nothing is taken or
    /// recorded behind the person's back after a visit to System Settings.
    private func allow(_ permission: PermissionKind) {
        let refused = refused
        Task { [weak self, services] in
            guard await services.permissionCenter.ask(permission), let self, let refused, phase == .idle else { return }
            begin(refused.purpose, refused.mode)
        }
    }

    private func copyText(of item: CaptureItem) async {
        do {
            let png = try await CaptureStore.png(CaptureStore.load(item.fileURL))
            let text = try await services.capture.recognizeText(in: png).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { services.system.copyToClipboard(text) }
            notch.send(.show(CapturePeeks.text(text, of: item)))
        } catch { notch.send(.show(CapturePeeks.notCopied(error))) }
    }

    private func askAssistant(about item: CaptureItem) async {
        do {
            let attachment = try await EditorOutput.attachment(CaptureStore.load(item.fileURL))
            services.handoff.ask(AssistantDraft(context: AssistantContext(images: [attachment])), in: notch)
        } catch { notch.send(.show(CapturePeeks.notOpened(error))) }
    }

    // MARK: Capture service

    private var detailed: (any DetailedCaptureService)? { services.capture as? any DetailedCaptureService }
    private var files: CaptureFiles { dependencies.files ?? detailed?.files ?? CaptureFiles() }
}
