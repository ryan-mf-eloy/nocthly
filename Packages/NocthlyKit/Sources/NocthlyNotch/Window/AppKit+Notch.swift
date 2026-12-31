import AppKit
import NocthlyCore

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

extension KeyModifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.command) { insert(.command) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.control) { insert(.control) }
    }
}
