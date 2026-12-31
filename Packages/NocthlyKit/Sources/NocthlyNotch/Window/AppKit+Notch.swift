import AppKit
import NocthlyCore
import NocthlyDesign

extension ScreenMetrics {
    public init(screen: NSScreen) {
        self.init(
            frame: screen.frame,
            topSafeInset: screen.safeAreaInsets.top,
            auxiliaryLeftWidth: screen.auxiliaryTopLeftArea?.width,
            auxiliaryRightWidth: screen.auxiliaryTopRightArea?.width,
            menuBarHeight: screen.frame.maxY - screen.visibleFrame.maxY
        )
    }
}

extension ScreenCandidate {
    init(screen: NSScreen) {
        self.init(
            id: screen.displayID, frame: screen.frame,
            hasNotch: NotchGeometry.resolve(ScreenMetrics(screen: screen)).isPhysical
        )
    }
}

extension NSScreen {
    /// Zero, the null display, when the system does not say.
    public var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

extension FingerMove {
    init(_ event: NSEvent) {
        self.init(
            phase: event.fingerPhase, deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY,
            isInverted: event.isDirectionInvertedFromDevice, isPrecise: event.hasPreciseScrollingDeltas, time: event.timestamp
        )
    }
}

extension NSEvent {
    /// Of something that is scrolled.
    var fingerPhase: FingerMove.Phase {
        if momentumPhase != [] { return .inertia }
        if phase == [] { return .wheel }
        switch phase {
        case .mayBegin: return .resting
        case .began: return .began
        case .ended: return .ended
        case .cancelled: return .cancelled
        default: return .moved
        }
    }
}

extension KeyModifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.command) { insert(.command) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.control) { insert(.control) }
    }
}

extension NSView {
    /// Whether something at this point of the window moves along an axis with the fingers.
    func scrolls(_ axis: NSUserInterfaceLayoutOrientation, at point: NSPoint) -> Bool {
        guard !isHidden, visibleRect.contains(convert(point, from: nil)) else { return false }
        // A page of the web decides by itself, and does not tell.
        if self is any TakesKeyboard { return true }
        if let view = self as? any TakesFingers, view.movesWithFingers { return true }
        if let scroll = self as? NSScrollView, let document = scroll.documentView {
            let (content, room) = (document.frame.size, scroll.contentView.bounds.size)
            if axis == .horizontal ? content.width > room.width + 1 : content.height > room.height + 1 { return true }
        }
        return subviews.contains { $0.scrolls(axis, at: point) }
    }

    /// Whether a pinch at this point of the window belongs to what is there.
    func zooms(at point: NSPoint) -> Bool {
        guard !isHidden, visibleRect.contains(convert(point, from: nil)) else { return false }
        return self is any TakesFingers || subviews.contains { $0.zooms(at: point) }
    }
}
