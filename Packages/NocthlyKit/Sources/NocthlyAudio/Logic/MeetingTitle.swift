import Foundation

/// Finds the meeting's name in the titles of an app's windows.
enum MeetingTitle {
    /// Names of services in tab titles. Without one of them a browser window says nothing about the call.
    private static let services = ["meet", "zoom", "teams", "webex", "whereby", "jitsi", "huddle"]

    /// Titles that name the app or a part of it, not a meeting.
    private static let generic: Set<String> = [
        "zoom", "zoom workplace", "zoom meeting", "zoom webinar", "reunião zoom", "reunião do zoom", "microsoft teams",
        "teams nrc", "webex", "slack", "discord", "facetime", "whatsapp", "telegram", "signal", "chat", "calendar",
        "calendário", "activity", "atividade", "calls", "chamadas", "meet", "google meet", "settings", "ajustes",
        "configurações", "home", "início", "meeting", "reunião",
    ]

    /// - Parameter titles: front to back.
    static func find(in titles: [String], appName: String, isBrowser: Bool) -> String? {
        for title in titles {
            if isBrowser {
                let words = title.lowercased().split { !$0.isLetter }
                guard words.contains(where: { word in services.contains { word == $0 } }) else { continue }
            }
            if let name = clean(title, appName: appName) { return name }
        }
        return nil
    }

    /// The service of a call in a browser: "Meet – Weekly" is Google Meet. Only a whole part of the title counts, since any
    /// page may mention a service.
    /// - Parameter titles: front to back.
    static func service(in titles: [String]) -> String? {
        titles.lazy.compactMap { title in parts(of: title).lazy.compactMap { pages[$0.lowercased()] }.first }.first
    }

    private static let pages = [
        "meet": "Google Meet", "google meet": "Google Meet", "zoom": "Zoom", "zoom meeting": "Zoom", "zoom webinar": "Zoom",
        "reunião zoom": "Zoom", "reunião do zoom": "Zoom", "microsoft teams": "Microsoft Teams", "webex": "Webex", "cisco webex meetings": "Webex",
        "whereby": "Whereby", "jitsi meet": "Jitsi Meet",
    ]

    private static func parts(of title: String) -> [String] {
        title
            .replacing(/\s+[|–—·•-]\s+/, with: "\u{1F}")
            .split(separator: "\u{1F}")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// Drops the parts that name the app or the service: "Weekly | Microsoft Teams" is "Weekly".
    private static func clean(_ title: String, appName: String) -> String? {
        let ignored = generic.union([appName.lowercased()])
        let names = parts(of: title).filter { !$0.isEmpty && !ignored.contains($0.lowercased()) && !isNoise($0) }
        guard let name = names.first, name.count >= 3 else { return nil }
        return String(name.prefix(120))
    }

    /// Browser names, account addresses and Meet's room codes.
    private static func isNoise(_ part: String) -> Bool {
        MeetingApps.browsers.contains { $0.name.caseInsensitiveCompare(part) == .orderedSame }
            || part.contains("@")
            || part.wholeMatch(of: /[a-z]{3}-[a-z]{4}-[a-z]{3}/) != nil
    }
}
