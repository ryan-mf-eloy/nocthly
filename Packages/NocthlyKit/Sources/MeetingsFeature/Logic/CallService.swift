import Foundation
import NocthlyCore

/// The service a call happens in, as the catalog of marks knows it. `nil` for one without a mark.
nonisolated enum CallService {
    static func id(of event: CalendarEvent) -> String? { event.joinURL.flatMap(id) }
    static func id(of meeting: Meeting) -> String? { id(app: meeting.appName) }
    static func id(of call: DetectedMeeting) -> String? { bundles[call.bundleID.lowercased()] ?? id(app: call.appName) }

    static func id(of request: MeetingStartRequest) -> String? {
        request.call.flatMap { id(of: $0) } ?? request.event.flatMap { id(of: $0) }
    }

    /// The sound of a call in a browser cannot be told from the sound of its other pages.
    static func isInBrowser(_ call: DetectedMeeting) -> Bool {
        let bundle = call.bundleID.lowercased()
        return browsers.contains { bundle.hasPrefix($0) }
    }

    /// Only the host counts: the rest of the address was written by whoever sent the invitation.
    static func id(url: URL) -> String? {
        guard let host = url.host()?.lowercased() else { return nil }
        return hosts.first { host == $0.key || host.hasSuffix("." + $0.key) }?.value
    }

    /// "Microsoft Teams" and "Google Meet" are the names the detector gives.
    static func id(app name: String) -> String? {
        let name = name.lowercased()
        return names.first { name.contains($0.word) }?.id
    }

    private static let hosts = [
        "zoom.us": "zoom", "zoomgov.com": "zoom", "meet.google.com": "google-meet", "teams.microsoft.com": "teams",
        "teams.live.com": "teams", "slack.com": "slack", "discord.com": "discord",
    ]
    private static let bundles = [
        "us.zoom.xos": "zoom", "com.microsoft.teams": "teams", "com.microsoft.teams2": "teams",
        "com.tinyspeck.slackmacgap": "slack", "com.hnc.discord": "discord",
    ]
    /// How their bundle ids start.
    private static let browsers = [
        "com.apple.safari", "org.mozilla.", "com.google.chrome", "com.microsoft.edgemac", "com.brave.browser", "company.thebrowser.",
        "com.vivaldi.vivaldi", "com.operasoftware.opera", "org.chromium.",
    ]
    private static let names: [(word: String, id: String)] = [
        ("zoom", "zoom"), ("google meet", "google-meet"), ("teams", "teams"), ("slack", "slack"), ("discord", "discord"),
    ]
}
