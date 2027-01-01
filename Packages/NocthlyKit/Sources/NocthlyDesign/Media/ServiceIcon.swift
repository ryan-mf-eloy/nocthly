import NocthlyCore
import SwiftUI

/// How a service is recognised: its own mark, a symbol for what is built into Nocthly, or its initial.
nonisolated struct ServiceStyle: Hashable, Sendable {
    enum Glyph: Hashable, Sendable {
        /// A key of `BrandArt.sources`.
        case brand(String)
        case symbol(String)
        case monogram(String)
    }

    var glyph: Glyph
    var tint: NColorValue

    /// - Parameters:
    ///   - id: catalog id, e.g. "notion", or a `BackendID`.
    ///   - name: a service outside the catalog is recognised by the words of its name, and otherwise gets its initial.
    static func resolve(id: String?, name: String) -> ServiceStyle {
        if let id, let known = known[id] { return known.style }
        if let brand = brand(in: id) ?? brand(in: name) { return Known(brand, hex: tints[brand]).style }
        let initial = name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "?"
        return ServiceStyle(glyph: .monogram(initial), tint: color(for: name))
    }

    /// "Figma (dev)", "mcp.linear.app" and "GitHub Enterprise" are all recognised.
    static func brand(in text: String?) -> String? {
        guard let text else { return nil }
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let pairs = zip(words, words.dropFirst()).map { "\($0)-\($1)" }
        // The mark of the protocol stands for the protocol, not for whoever has it in the name.
        return (pairs + words).first { BrandArt.sources[$0] != nil && $0 != "mcp" }
    }

    /// A stable colour for a name. `hashValue` changes on every launch, so it cannot be used.
    static func color(for name: String) -> NColorValue { color(at: colorIndex(for: name)) }

    static func color(at index: Int) -> NColorValue { NColorValue(hex: palette[index]) ?? NTheme.Palette.accent }

    static func colorIndex(for name: String) -> Int {
        let hash = name.lowercased().utf8.reduce(UInt32(5381)) { $0 &* 33 &+ UInt32($1) }
        return Int(hash % UInt32(palette.count))
    }

    static let palette = ["#F5B8A0", "#9AD8C1", "#B7B3F5", "#F4D08B", "#9CC7F2", "#F2A8C5", "#C5DE8E", "#D8B4F0"]

    struct Known {
        var style: ServiceStyle
        init(_ brand: String, hex: String?) {
            style = ServiceStyle(glyph: .brand(brand), tint: hex.flatMap(NColorValue.init(hex:)) ?? NColorValue(white: 1))
        }
        init(symbol: String, hex: String = "#FFFFFF") {
            style = ServiceStyle(glyph: .symbol(symbol), tint: NColorValue(hex: hex) ?? NColorValue(white: 1))
        }
    }

    /// The colour of a service on lines and small text. Marks in white have none.
    static let tints = [
        "slack": "#E01E5A", "linear": "#8C97F5", "gmail": "#EA4335", "google-calendar": "#4285F4", "google-drive": "#34A853",
        "google-meet": "#00AC47", "obsidian": "#A88BFA", "granola": "#B5C94A", "higgsfield": "#DAFD55", "claude": "#D97757",
        "codex": "#7A9DFF", "gemini": "#6EA3FF", "antigravity": "#6EA3FF", "zoom": "#4F87FF", "teams": "#7B83EB", "figma": "#A259FF",
        "deepgram": "#E042FF", "dropbox": "#3D8BFF", "box": "#3D8BFF", "onedrive": "#28A8EA", "outlook": "#28A8EA", "icloud": "#3E9BFF",
        "gitlab": "#FC6D26", "posthog": "#F54E00", "superhuman": "#D4C7FF", "vidiq": "#2574F5",
    ]

    static let known: [String: Known] = {
        var known = Dictionary(uniqueKeysWithValues: BrandArt.sources.keys.map { ($0, Known($0, hex: tints[$0])) })
        for (id, brand) in [
            "anthropicAPI": "claude", "claudeCLI": "claude", "openAIAPI": "openai", "codexCLI": "codex",
            "geminiAPI": "gemini", "antigravityCLI": "antigravity", "appleOnDevice": "apple",
        ] {
            known[id] = Known(brand, hex: tints[brand])
        }
        // What is part of Nocthly or of the Mac.
        known["notes"] = Known(symbol: "note.text")
        known["meetings"] = Known(symbol: "waveform")
        known["calendar"] = Known(symbol: "calendar", hex: "#FF6B6B")
        known["captures"] = Known(symbol: "viewfinder")
        known["reminders"] = Known(symbol: "checklist", hex: "#FBBF24")
        known["projects"] = Known(symbol: "folder")
        known["skills"] = Known(symbol: "wand.and.stars")
        known["knowledge"] = Known(symbol: "books.vertical")
        known["memory"] = Known(symbol: "bookmark")
        return known
    }()
}

/// The mark of a service at the size of the text beside it, never on a plate.
public struct ServiceIcon: View {
    private let style: ServiceStyle
    private let size: CGFloat
    private let name: String

    /// - Parameters:
    ///   - id: catalog id ("notion", "slack"…), a `BackendID` raw value, or `nil`.
    ///   - name: the service's name, spoken by VoiceOver.
    public init(id: String?, name: String, size: CGFloat = 20) {
        style = .resolve(id: id, name: name)
        self.size = size
        self.name = name
    }

    /// The colour that identifies a service, light enough to be used on text and lines.
    public static func tint(id: String?, name: String) -> Color {
        ServiceStyle.resolve(id: id, name: name).tint.readable().color
    }

    public var body: some View {
        glyph
            .frame(width: size, height: size)
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityAddTraits(.isImage)
    }

    @ViewBuilder private var glyph: some View {
        switch style.glyph {
        case .brand(let brand):
            if let art = BrandArt.named(brand) { BrandLogo(art: art, side: size) }
        case .symbol(let symbol):
            Image(systemName: symbol).font(NTheme.Fonts.symbol(size * 0.8)).foregroundStyle(style.tint.color.opacity(0.85))
        case .monogram(let initial):
            NAvatar(initials: initial, color: style.tint.color, side: size)
        }
    }
}
