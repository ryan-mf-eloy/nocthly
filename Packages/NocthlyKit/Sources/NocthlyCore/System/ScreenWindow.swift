import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// A window on screen the way any app may see it. The title only comes with the permission to record the screen.
public struct ScreenWindow: Hashable, Sendable, Identifiable {
    public var id: UInt32
    public var owner: Int32
    /// 0 for the windows of apps, more for what floats above them.
    public var layer: Int
    public var alpha: Double
    /// In points from the top left of the main display, y down.
    public var frame: CGRect
    public var title: String

    public init(id: UInt32, owner: Int32, layer: Int = 0, alpha: Double = 1, frame: CGRect, title: String = "") {
        self.id = id
        self.owner = owner
        self.layer = layer
        self.alpha = alpha
        self.frame = frame
        self.title = title
    }
}

/// Whether the app may record the screen, told by what it sees. The answer macOS has for it keeps the first value for as
/// long as the app runs, so a switch turned on meanwhile would go unnoticed.
public enum ScreenAccess {
    /// Only an app with the permission reads the titles of the windows of others.
    /// - Returns: `nil` when no other app has a window to tell by.
    public static func verdict(_ windows: [ScreenWindow], own: Int32) -> Bool? {
        let others = windows.filter { $0.owner != own && $0.layer == 0 && $0.alpha > 0 }
        return others.isEmpty ? nil : others.contains { !$0.title.isEmpty }
    }
}

#if os(macOS)
extension ScreenWindow {
    /// Everything on screen, front to back. Never asks for a permission.
    public static func onScreen() -> [ScreenWindow] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        return read(CGWindowListCopyWindowInfo(options, kCGNullWindowID))
    }

    /// Looks at one window again, which costs much less than all of them. `nil` once it is gone or out of sight.
    public static func onScreen(id: UInt32) -> ScreenWindow? {
        guard id != kCGNullWindowID, let pointer = UnsafeRawPointer(bitPattern: UInt(id)) else { return nil }
        var values: [UnsafeRawPointer?] = [pointer]
        // The list holds the numbers themselves, not objects.
        guard let ids = CFArrayCreate(nil, &values, 1, nil) else { return nil }
        let info = CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]]
        guard let entry = info?.first, entry[kCGWindowIsOnscreen as String] as? Bool == true else { return nil }
        return ScreenWindow(entry)
    }

    private static func read(_ list: CFArray?) -> [ScreenWindow] {
        (list as? [[String: Any]] ?? []).compactMap(ScreenWindow.init)
    }

    private init?(_ entry: [String: Any]) {
        guard let id = (entry[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
              let owner = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
        else { return nil }
        self.init(
            id: id, owner: owner, layer: (entry[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0,
            alpha: (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1, frame: frame,
            title: entry[kCGWindowName as String] as? String ?? ""
        )
    }
}

extension ScreenAccess {
    /// The titles tell what is true now, but only by the way: Apple does not document it. The official answer is the one
    /// from when the app started, so it is believed when it says yes. Never asks.
    public static var isGranted: Bool {
        CGPreflightScreenCaptureAccess() || verdict(ScreenWindow.onScreen(), own: ProcessInfo.processInfo.processIdentifier) == true
    }
}
#endif
