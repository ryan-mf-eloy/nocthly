import Foundation

/// The pages of System Settings with the switches of each app. Apple does not document their addresses, and they have changed
/// once, so both forms are known.
public enum PrivacyPage {
    private static let forms = ["com.apple.preference.security", "com.apple.settings.PrivacySecurity.extension"]

    /// The ones to try, in order, for a list such as `Privacy_Pasteboard`.
    public static func addresses(_ list: String) -> [URL] {
        forms.compactMap { URL(string: "x-apple.systempreferences:\($0)?\(list)") }
    }

    /// The other addresses of the same page. Empty when it is not one of these.
    public static func alternatives(to url: URL) -> [URL] {
        if url == CalendarDesk.internetAccounts {
            return ["com.apple.preferences.internetaccounts", ""].compactMap { URL(string: "x-apple.systempreferences:\($0)") }
        }
        guard url.scheme == "x-apple.systempreferences", let list = url.query else { return [] }
        let all = addresses(list)
        return all.contains(url) ? all.filter { $0 != url } : []
    }
}
