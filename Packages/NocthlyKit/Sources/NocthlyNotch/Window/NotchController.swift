import AppKit
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Puts the notch on a screen and keeps it in step with the model: size, focus, clicks, shortcuts, screens.
public final class NotchController: NSObject {
    /// Whether the closed notch takes clicks during an activity. A recording does, for its stop button, and so
    /// does what plays, which opens the player. The others only inform, and following the pointer for a whole meeting
    /// would be a waste.
    public var activityTakesPointer: (LiveActivity) -> Bool = { activity in
        switch activity {
        case .recording, .playing: true
        case .meeting, .agentWorking, .answering, .permission, .greeting: false
        }
    }

    /// Draws a camera housing of this size on screens without one, to develop and to record demonstrations.
    public var simulatedHousing: CGSize?

    private let model: NotchModel
    private let settings: SettingsStore
    private let factory: StealthWindowFactory
    private let slots: NotchSlots
    private let presentation = NotchPresentation()
    private let monitors = EventMonitors()

    private var window: StealthWindow?
    private var geometry: NotchGeometry?
    private var screenID: CGDirectDisplayID?
    /// The mouse button went down inside the shape and is still held: the movement belongs to the panel even
    /// if it leaves the shape, as when selecting text.
    private var isPressing = false
    private var pressTask: Task<Void, Never>?
    private var gesture = Gesture.none
    private var opensWithPull = false
    /// What two fingers do over the notch while it is closed.
    private var pull = NotchPull()
    private var pullAreas = PullAreas()
    private let pullArea = PullArea(frame: .zero)
    private var pullWindow: StealthWindow?
    private var hintTask: Task<Void, Never>?
    /// Who had the keyboard before, in case the app itself was activated, e.g. by a file picker.
    private var previousApp: NSRunningApplication?
    /// When a text view last took an Esc, in seconds since the Mac started.
    private var lastTextEscape: TimeInterval?
    private var settingsTask: Task<Void, Never>?
    private var voiceOver: NSKeyValueObservation?
    private var transitionTask: Task<Void, Never>?

    /// What two fingers on the trackpad are doing.
    private enum Gesture {
        case none
        /// The events wait until it is known whose they are.
        case swipe(PanelSwipe, waiting: [NSEvent])
        case pinch(PanelPinch)
        /// The views have it, until the next one starts.
        case left
        /// It ended here, and what the trackpad sends by inertia must not scroll the next screen.
        case done
    }

    public init(model: NotchModel, settings: SettingsStore, factory: StealthWindowFactory, slots: NotchSlots) {
        self.model = model
        self.settings = settings
        self.factory = factory
        self.slots = slots
        super.init()
        monitors.onLocal = { [weak self] event in
            // Not `self?.handleLocal(event) ?? event`: that would let consumed events through.
            guard let self else { return event }
            return self.handleLocal(event)
        }
        monitors.onGlobal = { [weak self] event in self?.handleGlobal(event) }
        monitors.onGlobalScroll = { [weak self] event in self?.handleGlobalScroll(event) }
        pullArea.onScroll = { [weak self] event in self?.handlePull(event) }
        pullArea.onClick = { [weak self] in self?.openWhatIsThere() }
        pullArea.onPointer = { [weak self] isInside in self?.hint(isInside) }
        presentation.onNavigationResize = { [weak self] in self?.followPointer() }
        presentation.onUnusedEscape = { [weak self] in self?.window?.panel.escapeWasNotUsed() }
    }

    /// How two fingers over the closed notch are noticed now, to say with the measurements what they include.
    public var pullWatch: [String] {
        (pullWindow?.panel.isVisible == true ? ["area"] : []) + (monitors.watchesScrolling ? ["scrolling"] : [])
    }

    /// The screen the notch is on, `nil` when no display is connected.
    public var screen: NSScreen? { NSScreen.screens.first { $0.displayID == screenID } }

    // MARK: - Lifecycle

    public func start() {
        guard settingsTask == nil else { return }
        model.onChange = { [weak self] previous in self?.phaseChanged(from: previous) }
        model.onFit = { [weak self] in self?.fitPanel() }
        model.onKeyboard = { [weak self] in self?.updateWindow() }

        let center = NotificationCenter.default, workspace = NSWorkspace.shared.notificationCenter
        center.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        workspace.addObserver(
            self, selector: #selector(screensChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
        )
        workspace.addObserver(
            self, selector: #selector(accessibilityChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
        )

        voiceOver = NSWorkspace.shared.observe(\.isVoiceOverEnabled) { [weak self] _, _ in
            Task { @MainActor in self?.updateKeyboardRule() }
        }
        apply(settings.settings)
        settingsTask = Task { [weak self, updates = settings.updates()] in
            for await settings in updates { self?.apply(settings) }
        }
        place(isOpening: true)
        presentation.cut(to: model.state.phase)
        updateWindow()
        hideIfNothingToDraw()
    }

    public func stop() {
        model.onChange = nil
        model.onFit = nil
        model.onKeyboard = nil
        settingsTask?.cancel()
        settingsTask = nil
        voiceOver = nil
        transitionTask?.cancel()
        endPress()
        monitors.watch(.none)
        monitors.watchScrolling(false)
        hintTask?.cancel()
        pullWindow?.close()
        pullWindow = nil
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        window?.close()
        window = nil
        geometry = nil
        screenID = nil
    }

    /// Hides everything at once. Use this for the panic shortcut: unlike `NotchModel.send(.panic)`, it also
    /// cuts short a panel that was already closing.
    public func panic() {
        model.send(.panic)
        hideAtOnce()
    }

    /// Call before a system dialog that activates the app, such as a file picker, and `didDeactivate` after it.
    public func willActivate() { rememberFrontmostApp() }

    /// After a system dialog: the app the person was in is in front again.
    /// - Parameter takingKeyboard: the person was writing in the panel, and goes on.
    public func didDeactivate(takingKeyboard: Bool) {
        reactivatePreviousApp()
        guard takingKeyboard, model.state.isExpanded else { return }
        Task { [weak self] in
            // An app that comes to the front takes the keyboard with it.
            try? await Task.sleep(for: .milliseconds(150))
            self?.model.send(.borrowKeyboard)
        }
    }

    private func apply(_ settings: AppSettings) {
        model.closesOnOutsideClick = settings.general.closesOnOutsideClick
        updateKeyboardRule()
        updateReducedMotion(settings)
        factory.setHidesFromCapture(settings.privacy.hidesFromCapture)
        opensWithPull = settings.general.opensWithPull
        watchForPull()
    }

    /// VoiceOver reads the window that has the keyboard.
    private func updateKeyboardRule() {
        model.opensWithKeyboard = settings.settings.general.opensWithKeyboard || NSWorkspace.shared.isVoiceOverEnabled
    }

    private func updateReducedMotion(_ settings: AppSettings) {
        presentation.reducesMotion = settings.appearance.reducesMotion
            || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    @objc private func accessibilityChanged(_ notification: Notification) { updateReducedMotion(settings.settings) }

    // MARK: - Phases

    private func phaseChanged(from previous: NotchPhase) {
        if model.state.isPanicked {
            hideAtOnce()
            return
        }
        let phase = model.state.phase
        transitionTask?.cancel()
        endGesture()
        let opens = previous == .disguised || (phase.isExpanded && !previous.isExpanded)
        if opens, place(isOpening: true) {
            // On another screen it comes out of that screen's edge, not from where it was.
            presentation.cut(to: .disguised)
        }

        // The window first: views in a window that is not on screen do not animate.
        updateWindow()
        settle(after: presentation.show(phase, panelHeight: model.panelHeight))
    }

    private func fitPanel() {
        guard geometry != nil else { return }
        settle(after: presentation.fit(model.panelHeight))
    }

    private func settle(after duration: TimeInterval) {
        followPointer()
        transitionTask?.cancel()
        transitionTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.presentation.settle()
            self?.hideIfNothingToDraw()
        }
    }

    private func hideAtOnce() {
        transitionTask?.cancel()
        monitors.watch(.none)
        endPress()
        pull = NotchPull()
        watchForPull()
        guard let panel = window?.panel else { return }
        panel.acceptsKey = false
        panel.ignoresMouseEvents = true
        // The window server drops the window right away, without waiting for SwiftUI to draw.
        panel.orderOut(nil)
        panel.makeFirstResponder(nil)
        presentation.cut(to: .disguised)
        reactivatePreviousApp()
        guard plan.isVisible else { return }
        // On screen again only once its contents are the bare notch, or the old panel could flash.
        transitionTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            self?.window?.show()
        }
    }

    private var plan: NotchWindowPlan {
        NotchWindowPlan(
            phase: model.state.phase, hasKeyboard: model.hasKeyboard, hasPhysicalNotch: geometry?.isPhysical ?? false,
            activityTakesPointer: activityTakesPointer
        )
    }

    /// Applies everything of the plan except hiding, which waits for the closing animation.
    private func updateWindow() {
        guard let window, geometry != nil else { return }
        let plan = plan
        monitors.watch(plan.takesKeyboard ? .pointerAndKeys : plan.takesPointer ? .pointer : .none)
        if plan.takesKeyboard {
            window.panel.acceptsKey = true
            window.show(takingKeyboard: true)
        } else {
            releaseKeyboard(from: window.panel)
            window.show()
        }
        if !plan.takesPointer {
            endPress()
            window.panel.ignoresMouseEvents = true
        }
        watchForPull()
    }

    private func hideIfNothingToDraw() {
        if !plan.isVisible { window?.hide() }
    }

    // MARK: - Keyboard focus

    private func releaseKeyboard(from panel: StealthPanel) {
        guard panel.acceptsKey else { return }
        // Commits what a text field was editing while its screen still exists.
        panel.makeFirstResponder(nil)
        panel.acceptsKey = false
        if panel.isKeyWindow { factory.keyboardReturn.pass() }
    }

    private func rememberFrontmostApp() {
        let frontmost = NSWorkspace.shared.frontmostApplication
        previousApp = frontmost == NSRunningApplication.current ? nil : frontmost
    }

    /// The app is normally never active. A system dialog activates it, and must not leave the person typing into
    /// nothing.
    private func reactivatePreviousApp() {
        defer { previousApp = nil }
        guard NSApplication.shared.isActive, let previousApp, !previousApp.isTerminated else { return }
        NSApplication.shared.yieldActivation(to: previousApp)
        previousApp.activate(from: NSRunningApplication.current, options: [])
    }

    // MARK: - Screens

    @objc private func screensChanged(_ notification: Notification) {
        let hadScreen = geometry != nil
        if place(isOpening: false) || !hadScreen { presentation.cut(to: model.state.phase, panelHeight: model.panelHeight) }
        if plan.isVisible {
            // Spaces and display changes can leave the panel behind other windows.
            updateWindow()
            followPointer()
        } else {
            if presentation.isSettled { window?.hide() }
            watchForPull()
        }
    }

    private func notch(on screen: NSScreen) -> NotchGeometry {
        var geometry = NotchGeometry.resolve(ScreenMetrics(screen: screen))
        if let simulatedHousing, !geometry.isPhysical {
            geometry.size = simulatedHousing
            geometry.isPhysical = true
        }
        return geometry
    }

    /// Chooses the screen and moves the window there.
    /// - Returns: whether it is now on another screen.
    @discardableResult
    private func place(isOpening: Bool) -> Bool {
        let screens = NSScreen.screens
        let picked = ScreenPicker.pick(
            from: screens.map(ScreenCandidate.init), current: screenID, pointer: NSEvent.mouseLocation,
            followsPointer: settings.settings.general.followsPointerScreen, isOpening: isOpening
        )
        guard let screen = screens.first(where: { $0.displayID == picked }) else {
            // No display at all, e.g. between unplugging one and waking another. The state is kept.
            geometry = nil
            screenID = nil
            monitors.watch(.none)
            window?.hide()
            watchForPull()
            return false
        }

        let resolved = notch(on: screen)
        let moved = screenID != nil && screenID != screen.displayID
        screenID = screen.displayID
        let frame = resolved.canvasFrame(size: NotchLayout.canvas)
        if resolved != geometry {
            geometry = resolved
            model.notchSize = resolved.size
            model.hasPhysicalNotch = resolved.isPhysical
            presentation.place(notchSize: resolved.size, hasPhysicalNotch: resolved.isPhysical)
        }
        if let window {
            // The system may have moved the window by itself, even with the same geometry.
            if window.panel.frame != frame { window.panel.setFrame(frame, display: true) }
        } else {
            let window = factory.makeNotchWindow(frame: frame)
            window.setContent(NotchContainer(presentation: presentation, slots: slots))
            window.onReplace = { [weak self] in self?.followPointer() }
            window.onKeyboardLost = { [weak self] in self?.model.returnKeyboard() }
            window.panel.onKeyboardNeeded = { [weak self] in self?.model.send(.borrowKeyboard) }
            self.window = window
        }
        return moved
    }

    // MARK: - Pointer

    private var hitRegion: NotchHitRegion? {
        guard let window, geometry != nil else { return nil }
        return NotchHitRegion(
            canvas: window.panel.frame, shape: presentation.metrics,
            navigation: presentation.phase.hasNavigation ? presentation.navigationSize : nil
        )
    }

    private var isPointerInside: Bool { hitRegion?.contains(NSEvent.mouseLocation) ?? false }

    /// The window is much larger than the shape. It takes events only while the pointer is over something
    /// drawn, so everything else reaches the app behind.
    private func followPointer() {
        guard let panel = window?.panel, monitors.scope != .none, !isPressing else { return }
        let ignores = !isPointerInside
        if panel.ignoresMouseEvents != ignores { panel.ignoresMouseEvents = ignores }
    }

    /// Text views, controls and drag sessions read the mouse in a loop of their own, and the monitors see
    /// nothing until the button goes up, if even that. So its state is read while it is down.
    private func beginPress() {
        isPressing = true
        let dragged = NSPasteboard(name: .drag), before = dragged.changeCount
        pressTask?.cancel()
        pressTask = Task { [weak self] in
            while NSEvent.pressedMouseButtons != 0 {
                try? await Task.sleep(for: .milliseconds(30))
                guard let self, !Task.isCancelled else { return }
                // Something is being dragged out, and what lies behind the transparent part must be able to take it.
                if dragged.changeCount != before { self.isPressing = false }
                self.followPointer()
            }
            guard !Task.isCancelled else { return }
            self?.isPressing = false
            self?.followPointer()
        }
    }

    private func endPress() {
        isPressing = false
        pressTask?.cancel()
        pressTask = nil
    }

    /// A notice waits for a pointer that moves over it. One that was already resting there does not count: the notice
    /// would never leave.
    private func holdNotice() {
        if case .peek = model.state.phase { model.holdNotice(isPointerInside) }
    }

    private func handleGlobal(_ event: NSEvent) {
        followPointer()
        holdNotice()
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            // A click can arrive before the movement that led to it.
            if !isPointerInside { model.send(.outsideClick) }
        default:
            break
        }
    }

    private func handleLocal(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .keyDown:
            return handleKey(event)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            guard event.window === window?.panel else {
                // Another window of the app, e.g. the capture editor.
                if event.window != nil { model.send(.outsideClick) }
                return event
            }
            if isPointerInside {
                beginPress()
                return event
            }
            followPointer()
            model.send(.outsideClick)
            return nil
        case .mouseMoved, .leftMouseUp, .rightMouseUp, .otherMouseUp:
            endPress()
            followPointer()
            holdNotice()
            if event.type == .leftMouseUp, event.window === window?.panel { lendToSelection() }
            return event
        case .scrollWheel:
            guard event.window === window?.panel else { return event }
            guard opensWithPull, case .compact = model.state.phase else { return handleScroll(event) }
            handlePull(event)
            return nil
        case .magnify:
            return event.window === window?.panel ? handlePinch(event) : event
        default:
            followPointer()
            return event
        }
    }

    /// Text that is only there to be read was selected, and the next thing is ⌘C.
    private func lendToSelection() {
        guard !model.hasKeyboard else { return }
        Task { [weak self] in
            guard let text = self?.window?.panel.firstResponder as? NSText, !text.isEditable, text.selectedRange.length > 0
            else { return }
            self?.model.send(.borrowKeyboard)
        }
    }

    // MARK: - Fingers

    private func handleScroll(_ event: NSEvent) -> NSEvent? {
        // The wheel of a mouse has no phases, and is never a gesture.
        guard event.phase != [] || event.momentumPhase != [] else { return event }
        if event.phase == .mayBegin { return event }
        if event.phase == .began { gesture = .swipe(PanelSwipe(ground: ground(under: event)), waiting: []) }
        switch gesture {
        case .none, .left, .pinch: return event
        case .done: return nil
        case .swipe(var swipe, var waiting):
            let fingers = FingerMove(event), before = swipe.goal, wasLow = swipe.isLow
            let answer = swipe.move(x: fingers.x, y: fingers.y, at: fingers.time)
            var ticks = swipe.goal != before
            switch answer {
            case .wait: waiting.append(event)
            case .leave:
                gesture = .left
                for event in waiting { window?.panel.sendEvent(event) }
                return event
            case .slide(let offset): presentation.slide(to: offset)
            case .lift(let distance): if floatingNotice == nil { presentation.lift(to: distance) }
            case .drop(let distance):
                comeDown(by: distance, isEnough: swipe.isLow)
                ticks = swipe.isLow && !wasLow
            }
            gesture = .swipe(swipe, waiting: waiting)
            if ticks { tick() }
            if event.phase == .ended || event.phase == .cancelled {
                let goal = event.phase == .ended ? swipe.goal : nil
                // A tap of two fingers, or a movement too small to be one: the views may still want it.
                if answer == .wait { for event in waiting { window?.panel.sendEvent(event) } }
                let notice = goal == .close ? floatingNotice : nil
                finishGesture(notice == nil ? goal : nil)
                if let notice { model.send(.dismissPeek(id: notice)) }
            }
            return nil
        }
    }

    private func handlePinch(_ event: NSEvent) -> NSEvent? {
        if event.phase == .began {
            guard canClose, window?.panel.contentView?.zooms(at: event.locationInWindow) != true else { return event }
            gesture = .pinch(PanelPinch())
        }
        guard case .pinch(var pinch) = gesture else { return event }
        let before = pinch.closes
        presentation.lift(to: pinch.move(by: event.magnification))
        gesture = .pinch(pinch)
        if pinch.closes != before { tick() }
        if event.phase == .ended || event.phase == .cancelled {
            finishGesture(event.phase == .ended && pinch.closes ? .close : nil)
        }
        return nil
    }

    private func finishGesture(_ goal: PanelSwipe.Goal?) {
        gesture = .done
        guard let goal else { return settle(after: presentation.letGo()) }
        switch goal {
        case .close:
            if case .peek(let peek) = model.state.phase { model.send(.dismissPeek(id: peek.id)) } else { model.send(.close) }
        case .previous where model.back != nil:
            settle(after: presentation.letGo())
            model.goBack()
        case .previous, .next:
            // What was there when the fingers came may be gone.
            guard let tab = tab(goal == .next ? 1 : -1) else { return settle(after: presentation.letGo()) }
            model.send(.open(NotchRoute(tab: tab)))
        case .open:
            openWhatIsThere()
        }
    }

    /// The notice in the open panel that the pointer is over. Two fingers up send it away, and not the panel.
    private var floatingNotice: UUID? { model.state.phase.isExpanded ? model.state.heldNotice : nil }

    /// The phase changed under the fingers, e.g. by a shortcut. What they held goes back to its place.
    private func endGesture() {
        if pull.isHeld {
            pull = NotchPull()
            gesture = .done
            _ = presentation.letGo()
        }
        switch gesture {
        case .swipe, .pinch:
            gesture = .done
            _ = presentation.letGo()
        case .none, .left, .done: break
        }
    }

    private var canClose: Bool {
        switch model.state.phase {
        case .expanded(let route): route != .onboarding
        case .peek: true
        case .disguised, .compact: false
        }
    }

    private func tab(_ step: Int) -> NotchRoute.Tab? {
        let tabs = NotchRoute.Tab.allCases
        guard case .expanded(let route) = model.state.phase, let index = route.tab.flatMap(tabs.firstIndex(of:)),
              tabs.indices.contains(index + step) else { return nil }
        return tabs[index + step]
    }

    private func ground(under event: NSEvent) -> PanelSwipe.Ground {
        let hasBack = model.back != nil
        var ground = PanelSwipe.Ground(
            hasPrevious: hasBack || tab(-1) != nil, hasNext: !hasBack && tab(1) != nil, canClose: canClose
        )
        guard let content = window?.panel.contentView else { return ground }
        let point = event.locationInWindow
        // Below the menu bar a notice is only a notice.
        if opensWithPull, case .peek = model.state.phase {
            ground.canOpen = content.bounds.height - point.y <= (geometry?.size.height ?? 0)
        }
        ground.scrollsSideways = content.scrolls(.horizontal, at: point)
        // The strip beside the camera closes the panel over any screen.
        let isInHeader = content.bounds.height - point.y < (geometry?.size.height ?? 0) + NTheme.Space.s
        ground.scrollsVertically = !isInHeader && floatingNotice == nil && content.scrolls(.vertical, at: point)
        return ground
    }

    private func tick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    // MARK: - Pulling the closed notch

    /// While the panel lets everything through, something else has to notice the fingers: a window exactly over the camera
    /// housing and, on screens without one, where it would take the clicks of the menus, a look at what is scrolled.
    private func watchForPull() {
        var areas = PullAreas()
        if opensWithPull, let geometry, !plan.takesPointer {
            areas = PullAreas(
                screens: NSScreen.screens.map { PullAreas.Screen(id: $0.displayID, notch: notch(on: $0)) }, shown: screenID,
                width: NotchLayout.size(for: model.state.phase, notch: geometry.size).width,
                followsPointer: settings.settings.general.followsPointerScreen
            )
        }
        pullAreas = areas
        monitors.watchScrolling(!areas.pills.isEmpty)
        guard let housing = areas.housing else {
            hint(false)
            pullWindow?.hide()
            return
        }
        let window = pullWindow ?? factory.makePullWindow(frame: housing, content: pullArea)
        pullWindow = window
        if window.panel.frame != housing { window.panel.setFrame(housing, display: false) }
        window.show()
    }

    /// Something is scrolled somewhere on this Mac, and nearly never here: the first questions are the cheap ones.
    private func handleGlobalScroll(_ event: NSEvent) {
        if !pull.isHeld {
            let phase = event.fingerPhase
            guard phase == .began || phase == .wheel else { return }
            let point = NSEvent.mouseLocation
            guard pullAreas.isOverPill(point), isFree(point) else { return }
        }
        handlePull(event)
    }

    /// Whether the menu bar is in front there. When it hides, or an app is in full screen, what the app shows would move
    /// with the fingers.
    private func isFree(_ point: CGPoint) -> Bool {
        let number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        guard number > 0, let id = UInt32(exactly: number), let window = ScreenWindow.onScreen(id: id) else { return true }
        return PullAreas.isFree(level: window.layer, menuBar: NSWindow.Level.mainMenu.rawValue...NSWindow.Level.statusBar.rawValue)
    }

    private func handlePull(_ event: NSEvent) {
        switch pull.take(FingerMove(event)) {
        case .nothing:
            break
        case .drop(let distance, let isEnough, let ticks):
            comeDown(by: distance, isEnough: isEnough)
            if ticks { tick() }
        case .letGo:
            finishGesture(nil)
        case .open:
            finishGesture(.open)
        }
    }

    private func comeDown(by distance: CGFloat, isEnough: Bool) {
        if presentation.pull == nil {
            hintTask?.cancel()
            transitionTask?.cancel()
            // It opens on the screen the fingers are on.
            if place(isOpening: true) { presentation.cut(to: model.state.phase) }
            // Without a housing the panel was not on screen, and views do not animate there.
            window?.show()
        }
        presentation.pull(by: distance, isEnough: isEnough)
    }

    /// The player for what plays, what a notice is about, or the screen the person left.
    private func openWhatIsThere() {
        switch model.state.phase {
        case .compact(.playing):
            model.send(.open(.player))
        case .peek(let peek):
            guard let route = peek.route else { return model.send(.toggle) }
            model.send(.open(route))
            model.send(.dismissPeek(id: peek.id))
        case .disguised, .compact:
            model.send(.toggle)
        case .expanded:
            break
        }
    }

    /// The pointer that comes to rest on the camera housing finds it a little larger for a moment: there is something to
    /// pull.
    private func hint(_ isInside: Bool) {
        hintTask?.cancel()
        presentation.swell(false)
        guard isInside, canHint else { return }
        hintTask = Task { [weak self] in
            // Passing by on the way to a menu is not resting.
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled, let self, self.canHint else { return }
            self.presentation.swell(true)
            try? await Task.sleep(for: .milliseconds(180))
            if !Task.isCancelled { self.presentation.swell(false) }
        }
    }

    private var canHint: Bool {
        geometry?.isPhysical == true && presentation.isSettled && presentation.pull == nil && !presentation.reducesMotion
            && !model.state.isPanicked
    }

    // MARK: - Keys

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        guard let panel = window?.panel, event.window === panel, !needsEveryKey(panel.firstResponder) else { return event }
        let modifiers = KeyModifiers(event.modifierFlags)
        guard let command = NotchKeyCommand(keyCode: event.keyCode, characters: event.characters, modifiers: modifiers)
        else { return event }

        switch command {
        case .escape:
            guard !event.isARepeat, !isEscapeUsed(event, in: panel) else { break }
            // Those who live by the keyboard go back one step at a time, inside a screen too.
            if model.opensWithKeyboard, model.goBack() { break }
            model.send(.escape)
        case .tab, .settings:
            // The first run has to be finished or skipped on purpose.
            guard model.state.route != .onboarding else { return event }
            if case .tab(let tab) = command {
                model.send(.open(NotchRoute(tab: tab)))
            } else if model.state.route.tab != .settings {
                model.send(.open(.settings(.general)))
            }
        }
        return nil
    }

    /// Text views of AppKit may keep Esc without doing anything visible. The second in a row always counts,
    /// so the way out of the panel never depends on them.
    private func isEscapeUsed(_ event: NSEvent, in panel: StealthPanel) -> Bool {
        let isInText = panel.firstResponder is NSTextView
        guard panel.offerEscape(event) else {
            lastTextEscape = nil
            return false
        }
        guard isInText else { return true }
        let isSecond = lastTextEscape.map { event.timestamp - $0 < 1 } ?? false
        lastTextEscape = isSecond ? nil : event.timestamp
        return !isSecond
    }

    /// Esc cancels an accent or a Japanese word being composed, and a shortcut being recorded takes any key.
    private func needsEveryKey(_ responder: NSResponder?) -> Bool {
        if let input = responder as? any NSTextInputClient, input.hasMarkedText() { return true }
        return responder is any TakesEveryKey
    }
}
