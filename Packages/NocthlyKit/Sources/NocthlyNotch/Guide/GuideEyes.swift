import AppKit
import NocthlyCore

/// What the guide sees of System Settings, which it may not touch. Nothing here asks for a permission.
struct GuideEyes {
    struct Sight {
        /// In the coordinates of AppKit. `nil` when it is not on screen, or another app is in front.
        var window: CGRect?
        /// The password or Touch ID of macOS is up.
        var isPrivate = false
    }

    private static let settings = "com.apple.systempreferences"
    private static let privateAgents = ["com.apple.SecurityAgent", "com.apple.LocalAuthentication.UIAgent"]

    /// The window seen last, which is much cheaper to look at than all of them.
    private var known: UInt32?

    /// - Parameter isQuick: only looks at where the window it knows went.
    mutating func look(isQuick: Bool) -> Sight {
        let height = NSScreen.screens.first?.frame.maxY ?? 0
        if isQuick, let known, let window = ScreenWindow.onScreen(id: known) {
            return Sight(window: GuideGeometry.flipped(window.frame, mainHeight: height))
        }
        let windows = ScreenWindow.onScreen()
        let agents = Self.privateAgents.flatMap(NSRunningApplication.runningApplications(withBundleIdentifier:)).map(\.processIdentifier)
        let isPrivate = windows.contains { $0.alpha > 0 && $0.frame.width > 60 && agents.contains($0.owner) }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.settings).first, app.isActive,
              let window = GuideGeometry.mainWindow(of: app.processIdentifier, in: windows)
        else {
            known = nil
            return Sight(isPrivate: isPrivate)
        }
        known = window.id
        return Sight(window: GuideGeometry.flipped(window.frame, mainHeight: height), isPrivate: isPrivate)
    }
}
