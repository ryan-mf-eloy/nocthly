import CoreGraphics
import Foundation
import NocthlyCapture
import NocthlyCore
import Observation

/// The state of the overlay, shared by the overlays of every display.
///
/// It listens to pointer and keys, and ends by calling `onConfirm` or `onCancel`. Capturing is up to the flow.
@Observable
final class RegionPickerModel {
    nonisolated enum Step: Hashable, Sendable {
        case choosing
        /// Seconds left before the recording starts.
        case countdown(Int, CaptureTarget)
        /// The picture is being taken.
        case flash(CaptureTarget)

        var target: CaptureTarget? {
            switch self {
            case .choosing: nil
            case .countdown(_, let target), .flash(let target): target
            }
        }
    }

    nonisolated enum PointerPhase: Hashable, Sendable { case moved, down, dragged, up }

    let displays: [CaptureDisplay]
    let windows: [CapturableWindow]
    /// False while a recording is already running: only one can.
    let canRecord: Bool
    private(set) var purpose: CapturePurpose
    private(set) var mode: CaptureMode
    private(set) var step: Step = .choosing
    private(set) var selection: RegionSelection
    /// The area stays on screen, with grips, until it is confirmed.
    private(set) var isAdjusting = false
    /// Hides the magnifier while the pointer uses the bar.
    var isPointerOnBar = false
    /// Pictures of the displays taken as the overlay came up, for the magnifier.
    private(set) var stills: [UInt32: CapturedImage] = [:]
    /// How loud the microphone is, while the strip shows it. `nil` without permission to listen.
    private(set) var microphoneLevel: Float?
    /// Words of help over the strip, until the person has captured a few times.
    let showsHints: Bool
    /// Seconds before a recording starts, or none.
    var countsDown: Bool { didSet { defaults.set(countsDown, forKey: Self.countdownKey) } }

    @ObservationIgnored var onConfirm: (CaptureTarget) -> Void = { _ in }
    @ObservationIgnored var onCancel: () -> Void = {}
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let microphone: (() -> AsyncStream<Float>)?

    static let capturesKey = "capture.taken"
    static let hintedCaptures = 3
    static let countdownKey = "capture.recordingCountsDown"
    static let magnifierRadius = 8

    init(
        displays: [CaptureDisplay], windows: [CapturableWindow], mode: CaptureMode, purpose: CapturePurpose,
        pointer: CGPoint, canRecord: Bool = true, settings: SettingsStore, defaults: UserDefaults = .standard,
        microphone: (() -> AsyncStream<Float>)? = nil
    ) {
        self.displays = displays
        self.windows = windows
        self.mode = mode
        self.purpose = purpose
        self.canRecord = canRecord
        self.settings = settings
        self.defaults = defaults
        self.microphone = microphone
        showsHints = defaults.integer(forKey: Self.capturesKey) < Self.hintedCaptures
        countsDown = defaults.bool(forKey: Self.countdownKey)
        selection = RegionSelection(displays: displays, windows: windows, mode: mode == .window ? .window : .region, pointer: pointer)
    }

    var recordsMicrophone: Bool {
        get { settings.settings.capture.recordsMicrophone }
        set { settings.settings.capture.recordsMicrophone = newValue }
    }

    var recordsSystemAudio: Bool {
        get { settings.settings.capture.recordsSystemAudio }
        set { settings.settings.capture.recordsSystemAudio = newValue }
    }

    // MARK: Drawing

    /// The display that shows the bar and the magnifier.
    var activeDisplay: UInt32? { selection.displayID ?? selection.pointerDisplay?.id }

    /// The part of a display that is or would be captured, in its own points.
    func bright(on display: CaptureDisplay) -> CGRect? {
        if let target = step.target { return area(of: target, on: display) }
        switch mode {
        case .area: return selection.localRect(on: display)
        case .window: return selection.highlightedWindow.flatMap { area(of: .window(id: $0.id), on: display) }
        case .screen: return selection.pointerDisplay?.id == display.id ? CGRect(origin: .zero, size: display.frame.size) : nil
        }
    }

    private func area(of target: CaptureTarget, on display: CaptureDisplay) -> CGRect? {
        let bounds = CGRect(origin: .zero, size: display.frame.size)
        switch target {
        case .display(let id): return id == display.id ? bounds : nil
        case .region(let id, let rect): return id == display.id ? rect : nil
        case .window(let id):
            guard let window = windows.first(where: { $0.id == id }) else { return nil }
            let visible = display.local(window.frame).intersection(bounds)
            return visible.isNull || visible.isEmpty ? nil : visible
        }
    }

    /// Size of the result in pixels, on the display that owns it.
    func resultSize(on display: CaptureDisplay) -> PixelSize? {
        switch mode {
        case .area:
            return selection.displayID == display.id ? selection.pixelSize : nil
        case .window:
            guard let window = selection.highlightedWindow, selection.pointerDisplay?.id == display.id else { return nil }
            return PixelSize(points: window.frame.size, scale: display.scale)
        case .screen:
            return selection.pointerDisplay?.id == display.id ? PixelSize(points: display.frame.size, scale: display.scale) : nil
        }
    }

    /// The crosshair and the magnifier help to place a corner. They are in the way of everything else.
    func isAiming(on display: CaptureDisplay) -> Bool {
        guard step == .choosing, mode == .area, !isPointerOnBar, selection.pointerDisplay?.id == display.id else { return false }
        return selection.isDragging || selection.rect == nil
    }

    var showsGrips: Bool { step == .choosing && mode == .area && isAdjusting && selection.rect != nil }

    /// The bar leaves while an area is drawn, so that it can be drawn anywhere.
    var showsBar: Bool { step == .choosing && !selection.isDragging }

    /// Only an area that waits for an answer needs a button.
    var showsConfirm: Bool { mode == .area && isAdjusting && selection.target != nil }

    /// The red button. A window is recorded by clicking it, so there the button waits.
    var canStart: Bool { mode == .screen || showsConfirm }

    // MARK: Microphone

    var wantsMicrophoneLevel: Bool { step == .choosing && purpose == .recording && recordsMicrophone }

    /// Runs with the strip and ends with it, or when the voice is left out.
    func followMicrophone() async {
        guard wantsMicrophoneLevel, let microphone else { return microphoneLevel = nil }
        for await level in microphone() { microphoneLevel = level }
        microphoneLevel = nil
    }

    // MARK: Steps

    /// One capture more, and one less to need the hints.
    func learn() {
        let taken = defaults.integer(forKey: Self.capturesKey)
        if taken < Self.hintedCaptures { defaults.set(taken + 1, forKey: Self.capturesKey) }
    }

    func showStill(_ image: CapturedImage, of display: UInt32) { stills[display] = image }

    func count(_ seconds: Int, target: CaptureTarget) { step = .countdown(seconds, target) }

    func flash(_ target: CaptureTarget) { step = .flash(target) }

    // MARK: Choices

    func choose(_ mode: CaptureMode) {
        guard step == .choosing, mode != self.mode else { return }
        self.mode = mode
        restart()
    }

    func choose(_ purpose: CapturePurpose) {
        guard step == .choosing, purpose != self.purpose, purpose == .screenshot || canRecord else { return }
        self.purpose = purpose
        // A finished area is worth keeping: only what happens to it changes.
        if selection.rect != nil { isAdjusting = true }
    }

    private func restart() {
        isAdjusting = false
        selection = RegionSelection(
            displays: displays, windows: windows, mode: mode == .window ? .window : .region, pointer: selection.pointer
        )
    }

    // MARK: Pointer

    /// - Parameters:
    ///   - point: in the shared coordinate system.
    ///   - keepsArea: Option, to adjust the area of a screenshot before taking it.
    func pointer(
        _ phase: PointerPhase, at point: CGPoint, modifiers: RegionSelection.Modifiers = [], keepsArea: Bool = false
    ) {
        guard step == .choosing else { return }
        if mode == .screen {
            handle(.pointerMoved(point))
            if phase == .up { confirm() }
            return
        }
        if modifiers != selection.modifiers { handle(.modifiersChanged(modifiers)) }
        switch phase {
        case .moved: handle(.pointerMoved(point))
        case .down: handle(.pointerDown(point))
        case .dragged: handle(.pointerDragged(point))
        case .up:
            let waits = purpose == .recording || isAdjusting || keepsArea
            selection.confirmsOnRelease = !waits
            handle(.pointerUp(point))
            isAdjusting = mode == .area && selection.rect != nil
        }
    }

    func modifiersChanged(_ modifiers: RegionSelection.Modifiers) {
        guard step == .choosing, mode == .area else { return }
        handle(.modifiersChanged(modifiers))
    }

    // MARK: Keys

    func press(_ key: PickerKey, isRepeat: Bool = false) {
        if key == .cancel { return onCancel() }
        guard step == .choosing else { return }
        switch key {
        case .cancel: break
        case .confirm: confirm()
        case .space:
            if selection.isDragging { handle(.spaceDown) } else if !isRepeat { choose(mode == .area ? .window : .area) }
        case .mode(let mode): choose(mode)
        case .switchPurpose: choose(purpose == .screenshot ? .recording : .screenshot)
        case .toggleMicrophone: if purpose == .recording { recordsMicrophone.toggle() }
        case .toggleSystemAudio: if purpose == .recording { recordsSystemAudio.toggle() }
        case .toggleCountdown: if purpose == .recording { countsDown.toggle() }
        case .arrow(let dx, let dy, let resizes): nudge(dx: dx, dy: dy, resizes: resizes)
        }
    }

    func releaseSpace() { handle(.spaceUp) }

    func confirm() {
        guard step == .choosing else { return }
        switch mode {
        case .screen:
            if let display = selection.pointerDisplay { onConfirm(.display(id: display.id)) }
        case .window:
            handle(.confirm)
        case .area:
            if selection.rect == nil { placeArea() } else { handle(.confirm) }
        }
    }

    /// Without a mouse: an area in the middle of the display, to be moved and resized with the arrows.
    private func placeArea() {
        guard let display = selection.pointerDisplay else { return }
        let frame = display.frame
        let size = CGSize(width: (frame.width * 0.5).rounded(), height: (frame.height * 0.5).rounded())
        let start = CGPoint(x: (frame.midX - size.width / 2).rounded(), y: (frame.midY - size.height / 2).rounded())
        drag(from: start, to: CGPoint(x: start.x + size.width, y: start.y + size.height))
        isAdjusting = selection.rect != nil
    }

    private func nudge(dx: CGFloat, dy: CGFloat, resizes: Bool) {
        guard mode == .area, !selection.isDragging, let rect = selection.rect else { return }
        isAdjusting = true
        guard resizes else { return handle(.nudge(dx: dx, dy: dy)) }
        let corner = CGPoint(x: rect.maxX, y: rect.maxY)
        drag(from: corner, to: CGPoint(
            x: max(rect.minX + selection.minimumSide, corner.x + dx), y: max(rect.minY + selection.minimumSide, corner.y + dy)
        ))
    }

    /// A drag made by the keyboard: it does not stick to windows, does not confirm and leaves the pointer alone.
    private func drag(from start: CGPoint, to end: CGPoint) {
        var copy = selection
        let pointer = copy.pointer
        let modifiers = copy.modifiers
        copy.confirmsOnRelease = false
        _ = copy.handle(.modifiersChanged(.ignoresSnapping))
        _ = copy.handle(.pointerDown(start))
        _ = copy.handle(.pointerDragged(end))
        _ = copy.handle(.pointerUp(end))
        _ = copy.handle(.modifiersChanged(modifiers))
        _ = copy.handle(.pointerMoved(pointer))
        selection = copy
    }

    private func handle(_ event: RegionSelection.Event) {
        var copy = selection
        let outcome = copy.handle(event)
        guard outcome != .unchanged else { return }
        selection = copy
        switch outcome {
        case .unchanged, .updated: break
        case .confirmed(let target): onConfirm(target)
        case .cancelled: onCancel()
        }
    }
}
