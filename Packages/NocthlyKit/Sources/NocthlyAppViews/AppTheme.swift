import Foundation
import NocthlyDesign

/// Nocthly's look, in the CSS variables of the MCP Apps standard.
enum AppTheme {
    static let variables: [String: String] = {
        let palette = NTheme.Palette.self
        let white = palette.textPrimary
        let dark = palette.panel
        var styles: [String: String] = [
            "--color-background-primary": css(dark.withOpacity(0)),
            "--color-background-secondary": css(palette.surface), "--color-background-tertiary": css(palette.surfaceActive),
            "--color-background-inverse": css(white), "--color-background-ghost": css(dark.withOpacity(0)),
            "--color-background-disabled": css(white.withOpacity(0.05)),
            "--color-text-primary": css(white), "--color-text-secondary": css(palette.textSecondary),
            "--color-text-tertiary": css(white.withOpacity(0.5)), "--color-text-inverse": css(dark),
            "--color-text-disabled": css(palette.textTertiary), "--color-text-ghost": css(palette.textSecondary),
            "--color-text-info": css(palette.accentText),
            "--color-border-primary": css(white.withOpacity(0.2)), "--color-border-secondary": css(palette.line),
            "--color-border-tertiary": css(white.withOpacity(0.06)), "--color-border-inverse": css(dark.withOpacity(0.2)),
            "--color-border-ghost": css(dark.withOpacity(0)), "--color-border-disabled": css(white.withOpacity(0.05)),
            "--color-ring-primary": css(palette.accent), "--color-ring-secondary": css(white.withOpacity(0.3)),
            "--color-ring-inverse": css(dark.withOpacity(0.4)),
            "--font-sans": sans, "--font-mono": "\"Geist Mono\", ui-monospace, Menlo, monospace",
            "--font-weight-normal": "400", "--font-weight-medium": "500", "--font-weight-semibold": "600",
            // There is no heavier weight than this in the app.
            "--font-weight-bold": "600",
            "--border-radius-xs": "4px", "--border-radius-sm": px(NTheme.Radius.small), "--border-radius-md": "8px",
            "--border-radius-lg": px(NTheme.Radius.control), "--border-radius-xl": px(NTheme.Radius.card),
            "--border-radius-full": "9999px", "--border-width-regular": "1px",
            "--shadow-hairline": "0 0 0 1px rgba(255, 255, 255, 0.08)", "--shadow-sm": "0 1px 3px rgba(0, 0, 0, 0.4)",
            "--shadow-md": "0 4px 12px rgba(0, 0, 0, 0.5)", "--shadow-lg": "0 12px 32px rgba(0, 0, 0, 0.6)",
        ]
        let states = [
            "info": palette.accent, "danger": palette.danger, "success": palette.success, "warning": palette.warning,
        ]
        for (name, color) in states {
            styles["--color-background-\(name)"] = css(color.withOpacity(0.16))
            styles["--color-border-\(name)"] = css(color.withOpacity(0.4))
            styles["--color-ring-\(name)"] = css(color)
            if name != "info" { styles["--color-text-\(name)"] = css(color) }
        }
        let text: [(String, Int, Int)] = [("xs", 11, 15), ("sm", 12, 17), ("md", 13, 19), ("lg", 15, 22)]
        for (name, size, line) in text {
            styles["--font-text-\(name)-size"] = "\(size)px"
            styles["--font-text-\(name)-line-height"] = "\(line)px"
        }
        let headings: [(String, Int, Int)] = [
            ("xs", 12, 16), ("sm", 13, 18), ("md", 15, 20), ("lg", 17, 22), ("xl", 19, 24), ("2xl", 22, 28), ("3xl", 26, 32),
        ]
        for (name, size, line) in headings {
            styles["--font-heading-\(name)-size"] = "\(size)px"
            styles["--font-heading-\(name)-line-height"] = "\(line)px"
        }
        return styles
    }()

    private static let sans = "Geist, -apple-system, system-ui, sans-serif"

    /// The interface's letters by the address that a page finds them at, inside its own origin: a page has no network,
    /// and does not see the fonts of the process that shows it.
    static let fonts: [String: URL] = {
        let files = NTypeface.Weight.allCases.map { NTypeface.file($0) } + [NTypeface.file(.regular, isMono: true)]
        return Dictionary(files.compactMap { $0.map { ("/nocthly/" + $0.lastPathComponent, $0) } }) { first, _ in first }
    }()

    private static let fontFaces = [("Geist", "Geist-Regular", 400), ("Geist", "Geist-Medium", 500), ("Geist", "Geist-SemiBold", 600), ("Geist Mono", "GeistMono-Regular", 400)]
        .map { "@font-face{font-family:'\($0)';font-weight:\($2);src:url(/nocthly/\($1).ttf)}" }.joined()

    /// What is behind a page: the black of the panel.
    static let ground = css(NTheme.Palette.panel)

    /// What a page looks like before its own styles, which always win over these.
    static let baseStyle = """
        <style>\(fontFaces):where(html){color-scheme:dark;background:\(ground);-webkit-text-size-adjust:none}\
        :where(body){margin:0;color:#fff;font:400 13px/1.5 \(sans)}\
        :where(a){color:\(css(NTheme.Palette.accentText))}</style>
        """

    static func css(_ color: NColorValue) -> String {
        func channel(_ value: Double) -> Int { Int((value * 255).rounded()) }
        let opacity = (color.opacity * 1000).rounded() / 1000
        return "rgba(\(channel(color.red)), \(channel(color.green)), \(channel(color.blue)), \(opacity))"
    }

    private static func px(_ value: CGFloat) -> String { "\(Int(value))px" }
}
