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
            // The icon of an app has a margin inside, and a mark has none.
            ServiceIcon(id: nil, name: name, size: size * 0.82).frame(width: size, height: size)
        }
    }
}

/// The icons of the apps on this Mac, asked for once each.
final class AppIcons {
    static let shared = AppIcons()

    private var icons: [String: NSImage?] = [:]
    private var colors: [String: CoverColors] = [:]

    func icon(of id: String) -> NSImage? {
        if let known = icons[id] { return known }
        let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            .map { NSWorkspace.shared.icon(forFile: $0.path(percentEncoded: false)) }
        icons[id] = .some(icon)
        return icon
    }

    /// The colours of an app are the ones of its icon.
    func colors(of id: String, name: String) -> CoverColors {
        if let known = colors[id] { return known }
        var place = CGRect(x: 0, y: 0, width: CoverDecoder.sampleSide, height: CoverDecoder.sampleSide)
        let image = icon(of: id)?.cgImage(forProposedRect: &place, context: nil, hints: nil)
        let found = image.map { CoverColors(pixels: CoverDecoder.pixels(of: $0)) } ?? CoverColors(tint: ServiceStyle.resolve(id: nil, name: name).tint)
        colors[id] = found
        return found
    }
}
