import Foundation
import NocthlyCore
import NocthlyMCP

#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// What a page may do, decided without WebKit.
nonisolated enum AppPolicy {
    // MARK: Navigation

    struct Navigation {
        var url: URL?
        /// The page has a single frame, so anything else is refused.
        var isMainFrame: Bool
        /// The person clicked a link.
        var isLink: Bool
        var isDownload: Bool
    }

    enum Verdict: Equatable {
        case allow, cancel
        /// Stay, and ask the person whether to open it in the browser.
        case ask(URL)
    }

    /// The page can load its own document once and move inside it. Nothing else.
    static func verdict(for navigation: Navigation, document: URL, hasLoaded: Bool) -> Verdict {
        guard let url = navigation.url, !navigation.isDownload else { return .cancel }
        if navigation.isMainFrame, withoutFragment(url) == withoutFragment(document) {
            return !hasLoaded || url.fragment != nil ? .allow : .cancel
        }
        if navigation.isLink, let link = link(url.absoluteString) { return .ask(link) }
        return .cancel
    }

    private static func withoutFragment(_ url: URL) -> String {
        String(url.absoluteString.prefix { $0 != "#" })
    }

    /// An address that may be offered to the browser or the mail app.
    static func link(_ text: String) -> URL? {
        guard text.count <= 4096, let url = URL(string: text), let scheme = url.scheme?.lowercased() else { return nil }
        switch scheme {
        case "https", "http": return url.host?.isEmpty == false && url.user == nil ? url : nil
        case "mailto": return url
        default: return nil
        }
    }

    // MARK: Headers

    /// `sandbox` only works as a header: no windows, no dialogs, no downloads, no way out of the frame.
    static func headers(for resource: AppResource) -> [String: String] {
        [
            "Content-Type": "text/html; charset=utf-8",
            "Content-Security-Policy": MCPAppPage.contentSecurityPolicy(for: resource)
                + "; sandbox allow-scripts allow-same-origin allow-forms",
            "Permissions-Policy": deniedFeatures.map { "\($0)=()" }.joined(separator: ", "),
            "Referrer-Policy": "no-referrer",
            "X-Content-Type-Options": "nosniff",
            "Cache-Control": "no-store",
        ]
    }

    private static let deniedFeatures = [
        "camera", "microphone", "geolocation", "display-capture", "payment", "usb", "hid", "serial", "bluetooth", "midi",
        "clipboard-read", "publickey-credentials-get", "publickey-credentials-create", "screen-wake-lock", "web-share",
        "picture-in-picture", "fullscreen", "accelerometer", "gyroscope", "magnetometer",
    ]

    /// A second wall behind the policy of the page, which does not cover connections made ahead of time: everything
    /// on the network is blocked but the declared places.
    static func contentRules(for resource: AppResource) -> String {
        func rule(_ filter: String, _ action: String) -> JSONValue {
            ["trigger": ["url-filter": .string(filter)], "action": ["type": .string(action)]]
        }
        let policy = MCPAppPage.contentSecurityPolicy(for: resource)
        let origins = policy.split(whereSeparator: { $0 == " " || $0 == ";" }).filter { $0.contains("://") }
        let allowed = Set(origins).sorted().map { origin in
            let parts = origin.split(separator: ":", maxSplits: 1)
            let host = parts[1].dropFirst(2)
            let isWild = host.hasPrefix("*.")
            let name = (isWild ? host.dropFirst(2) : host).replacingOccurrences(of: ".", with: "\\.")
            return rule("^\(parts[0])://" + (isWild ? "[^/]*\\." : "") + name + "[:/]", "ignore-previous-rules")
        }
        return JSONValue.array([rule("^https?://", "block"), rule("^wss?://", "block")] + allowed).jsonString
    }

    // MARK: Size

    static let minimumHeight: CGFloat = 44
    /// Until the app says how tall it is.
    static let initialHeight: CGFloat = 220

    static func height(_ wanted: Double, maximum: CGFloat) -> CGFloat {
        min(max(CGFloat(wanted).rounded(.up), minimumHeight), max(maximum, minimumHeight))
    }

    // MARK: Messages

    /// Short enough to be read whole in the question, so it can go at once. Anything longer goes to the field.
    static let readableLength = 280

    static func isReadable(_ message: String) -> Bool {
        message.count <= readableLength && message.split(separator: "\n", omittingEmptySubsequences: false).count <= 6
    }

    /// A text from outside without the characters nobody sees, which could hide or reorder part of it. A message goes
    /// to the assistant like this too: a model reads what the person cannot.
    static func visible(_ text: String) -> String {
        let hidden: [Unicode.GeneralCategory] = [.control, .format, .privateUse, .surrogate, .unassigned]
        return text.unicodeScalars.reduce(into: "") { result, scalar in
            switch scalar {
            // The last one only makes an emoji colourful.
            case "\n", "\u{FE0F}": result.unicodeScalars.append(scalar)
            case "\t": result.append(" ")
            default:
                let properties = scalar.properties
                guard !hidden.contains(properties.generalCategory), !properties.isDefaultIgnorableCodePoint else { return }
                result.unicodeScalars.append(scalar)
            }
        }
    }

    /// As much of a text from outside as a question shows.
    static func preview(_ text: String, limit: Int) -> String {
        let visible = visible(text)
        return visible.count > limit ? visible.prefix(limit).trimmingCharacters(in: .whitespacesAndNewlines) + "…" : visible
    }
}
