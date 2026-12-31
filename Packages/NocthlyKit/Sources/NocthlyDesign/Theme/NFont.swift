import AppKit
import CoreText
import NocthlyCore
import SwiftUI

/// The typeface of the interface: Geist, and Geist Mono for code. The files travel inside the app.
public nonisolated enum NTypeface: Sendable {
    public enum Weight: String, CaseIterable, Sendable {
        case regular = "Regular", medium = "Medium", semibold = "SemiBold"
    }

    public static func name(_ weight: Weight = .regular, italic: Bool = false) -> String {
        _ = isReady
        return switch (weight, italic) {
        case (.regular, true): "Geist-Italic"
        // There is no heavier italic than this in the app.
        case (_, true): "Geist-MediumItalic"
        default: "Geist-\(weight.rawValue)"
        }
    }

    public static func monoName(_ weight: Weight = .regular) -> String {
        _ = isReady
        return "GeistMono-\(weight.rawValue)"
    }

    public static func font(_ size: CGFloat, _ weight: Weight = .regular, italic: Bool = false) -> Font {
        .custom(name(weight, italic: italic), fixedSize: size)
    }

    public static func mono(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        .custom(monoName(weight), fixedSize: size)
    }

    /// For text views of AppKit. The system's font stands in when the file is missing.
    public static func platformFont(_ size: CGFloat, _ weight: Weight = .regular, italic: Bool = false) -> NSFont {
        NSFont(name: name(weight, italic: italic), size: size) ?? .systemFont(ofSize: size, weight: weight == .regular ? .regular : .semibold)
    }

    public static func platformMono(_ size: CGFloat, _ weight: Weight = .regular) -> NSFont {
        NSFont(name: monoName(weight), size: size) ?? .monospacedSystemFont(ofSize: size, weight: weight == .regular ? .regular : .semibold)
    }

    /// The file of a weight, for what does not draw with the fonts of this process, such as a web page.
    public static func file(_ weight: Weight = .regular, isMono: Bool = false) -> URL? {
        Bundle.module.url(forResource: "\(isMono ? "GeistMono" : "Geist")-\(weight.rawValue)", withExtension: "ttf", subdirectory: "Fonts")
    }

    /// Registers the files for this process, once, before the first font is made. Without them macOS uses its own font.
    static let isReady: Bool = {
        // macOS thickens letters on screens of any density unless the app says no. White on black it makes every weight
        // look bold. Read once, when the first text is drawn.
        UserDefaults.standard.set(0, forKey: "AppleFontSmoothing")
        guard let folder = Bundle.module.url(forResource: "Fonts", withExtension: nil),
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return false }
        return files.filter { $0.pathExtension == "ttf" }
            .map { CTFontManagerRegisterFontsForURL($0 as CFURL, .process, nil) }
            .allSatisfy(\.self)
    }()
}

/// Every size of text there is. Larger text is set tighter.
public nonisolated enum NTextStyle: CaseIterable, Sendable {
    /// 36: a number or an hour that is the point of the screen.
    case hero
    /// 22: the line to type in, the titles of the first run.
    case display
    /// 17: the name of the thing on a detail screen, an answer to say out loud.
    case heading
    /// 13.5 medium: the title of a screen.
    case title
    /// 13.5: text to read, such as an answer.
    case reading
    /// 12.5 medium: names, rows, buttons.
    case label
    /// 12.5.
    case body
    /// 11: times, places, everything that supports.
    case caption
    /// 11 medium.
    case captionStrong
    /// 11.5 monospaced.
    case code

    public var size: CGFloat {
        switch self {
        case .hero: 36
        case .display: 22
        case .heading: 17
        case .title, .reading: 13.5
        case .label, .body: 12.5
        case .caption, .captionStrong: 11
        case .code: 11.5
        }
    }

    public var weight: NTypeface.Weight {
        switch self {
        case .title, .label, .captionStrong: .medium
        default: .regular
        }
    }

    /// Points between letters.
    public var tracking: CGFloat {
        switch self {
        case .hero: -1.4
        case .display: -0.6
        case .heading: -0.3
        case .title, .reading: -0.11
        case .label, .body: -0.05
        case .caption, .captionStrong, .code: 0
        }
    }

    var platformFont: NSFont { self == .code ? NTypeface.platformMono(size) : NTypeface.platformFont(size, weight) }

    public var font: Font { self == .code ? NTypeface.mono(size) : NTypeface.font(size, weight) }
}

extension View {
    /// Sets the size, the weight and the spacing of a text style.
    public func nText(_ style: NTextStyle) -> some View {
        font(style.font).tracking(style.tracking)
    }

    /// The same, in the colours of the hierarchy: 100, 60 and 38% white.
    public func nText(_ style: NTextStyle, _ color: Color) -> some View {
        nText(style).foregroundStyle(color)
    }
}
