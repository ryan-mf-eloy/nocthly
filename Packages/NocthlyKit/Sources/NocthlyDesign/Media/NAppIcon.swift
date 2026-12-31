import AppKit
import SwiftUI

/// The icon of an app on this Mac, for something that comes from it. An app that is not installed gets its initial.
public struct NAppIcon: View {
    private let id: String
    private let name: String
    private let size: CGFloat

    /// - Parameters:
    ///   - id: bundle identifier.
    ///   - name: spoken by VoiceOver.
    public init(_ id: String, name: String, size: CGFloat = 16) {
        self.id = id
        self.name = name
        self.size = size
    }

    public var body: some View {
        if let icon = AppIcons.shared.icon(of: id) {
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: size, height: size)
                .accessibilityElement()
                .accessibilityLabel(name)
                .accessibilityAddTraits(.isImage)
        } else {
            ServiceIcon(id: nil, name: name, size: size)
        }
    }
}

/// The icons of the apps on this Mac, asked for once each.
public final class AppIcons {
    public static let shared = AppIcons()

    private var icons: [String: NSImage?] = [:]

    func icon(of id: String) -> NSImage? {
        if let known = icons[id] { return known }
        let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            .map { NSWorkspace.shared.icon(forFile: $0.path(percentEncoded: false)) }
        icons[id] = .some(icon)
        return icon
    }
}
