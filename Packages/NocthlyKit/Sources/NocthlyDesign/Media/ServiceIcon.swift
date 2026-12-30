import NocthlyCore
import SwiftUI

/// Nocthly's own glyph and colour for a service. Not the companies' logos.
nonisolated struct ServiceStyle: Hashable, Sendable {
    var symbol: String?
    var monogram: String
    var tint: NColorValue

    /// - Parameters:
    ///   - id: catalog id, e.g. "notion", or a `BackendID`.
    ///   - name: used for the initial and the colour of services outside the catalog.
    static func resolve(id: String?, name: String) -> ServiceStyle {
        let monogram = name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "?"
        guard let id, let known = catalog[id] else {
            return ServiceStyle(symbol: nil, monogram: monogram, tint: color(for: name))
        }
        return ServiceStyle(symbol: known.symbol, monogram: monogram, tint: NColorValue(hex: known.hex) ?? color(for: name))
    }

    /// A stable colour for a name. `hashValue` changes on every launch, so it cannot be used.
    static func color(for name: String) -> NColorValue {
        let hash = name.lowercased().utf8.reduce(UInt32(5381)) { $0 &* 33 &+ UInt32($1) }
        return NColorValue(hex: palette[Int(hash % UInt32(palette.count))]) ?? NTheme.Palette.accent
    }

    static let palette = ["#7C6CF2", "#2F8CEB", "#12A594", "#2E9E5B", "#C77420", "#D9544D", "#C2489B", "#5B6EE1"]

    static let catalog: [String: (symbol: String, hex: String)] = [
        "notion": ("doc.text.fill", "#6B7280"),
        "granola": ("waveform", "#8A9A2F"),
        "linear": ("checklist", "#5B6EE1"),
        "higgsfield": ("film.fill", "#C77420"),
        "slack": ("number", "#A2489B"),
        "gmail": ("envelope.fill", "#D9544D"),
        "google-calendar": ("calendar", "#2F8CEB"),
        "google-drive": ("folder.fill", "#2E9E5B"),
        "github": ("chevron.left.forwardslash.chevron.right", "#57606A"),
        "obsidian": ("diamond.fill", "#7C6CF2"),
        "anthropicAPI": ("sparkle", "#C2694A"),
        "claudeCLI": ("terminal.fill", "#C2694A"),
        "openAIAPI": ("hexagon.fill", "#12A594"),
        "codexCLI": ("terminal.fill", "#12A594"),
        "geminiAPI": ("sparkles", "#2F8CEB"),
        "antigravityCLI": ("terminal.fill", "#2F8CEB"),
        "appleOnDevice": ("laptopcomputer", "#6B7280"),
        // Built-in sources.
        "notes": ("note.text", "#B98419"),
        "meetings": ("person.2.fill", "#7C6CF2"),
        "calendar": ("calendar", "#D9544D"),
        "captures": ("camera.viewfinder", "#12A594"),
    ]
}

/// A small rounded square with the service's glyph, or its initial when it is not in the catalog.
public struct ServiceIcon: View {
    private let style: ServiceStyle
    private let size: CGFloat
    private let name: String

    /// - Parameters:
    ///   - id: catalog id ("notion", "slack"…), a `BackendID` raw value, or `nil`.
    ///   - name: the service's name, spoken by VoiceOver.
    public init(id: String?, name: String, size: CGFloat = 24) {
        style = .resolve(id: id, name: name)
        self.size = size
        self.name = name
    }

    /// The colour that identifies a service, light enough to be used on text and lines.
    public static func tint(id: String?, name: String) -> Color {
        ServiceStyle.resolve(id: id, name: name).tint.readable().color
    }

    public var body: some View {
        Group {
            if let symbol = style.symbol {
                Image(systemName: symbol).font(.system(size: size * 0.48, weight: .semibold))
            } else {
                Text(style.monogram).font(.system(size: size * 0.52, weight: .bold, design: .rounded))
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(style.tint.color, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityAddTraits(.isImage)
    }
}
