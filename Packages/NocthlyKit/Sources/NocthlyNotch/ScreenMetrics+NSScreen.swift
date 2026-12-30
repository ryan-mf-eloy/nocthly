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
