import Foundation

/// Finds the video-call link hidden in a calendar event, and tells whose it is.
public enum MeetingLink {
    private static let services: [(host: String, name: String)] = [
        ("zoom.us", "Zoom"), ("zoomgov.com", "Zoom"), ("meet.google.com", "Google Meet"),
        ("teams.microsoft.com", "Microsoft Teams"), ("teams.live.com", "Microsoft Teams"), ("webex.com", "Webex"),
        ("whereby.com", "Whereby"), ("facetime.apple.com", "FaceTime"), ("meet.jit.si", "Jitsi Meet"), ("app.slack.com", "Slack"),
        ("around.co", "Around"), ("gather.town", "Gather"), ("discord.com", "Discord"),
    ]

    /// The name of the service a link leads to. Only the host counts: the rest was written by whoever sent the invitation.
    public static func service(of url: URL) -> String? {
        guard let host = url.host()?.lowercased() else { return nil }
        return services.first { host == $0.host || host.hasSuffix("." + $0.host) }?.name
    }

    /// Whether a name is one of those `service(of:)` gives.
    public static func isService(_ name: String) -> Bool { services.contains { $0.name == name } }

    public static func find(in texts: [String?]) -> URL? {
        for text in texts.compactMap({ $0 }) {
            for match in text.matches(of: /https?:\/\/[^\s<>"'\)\]]+/) {
                // The end of a sentence is not part of the address.
                let address = String(match.output).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?"))
                if let url = URL(string: address), service(of: url) != nil { return url }
            }
        }
        return nil
    }
}
