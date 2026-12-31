import Foundation

/// Finds the video-call link hidden in a calendar event.
public enum MeetingLink {
    static let hosts = [
        "zoom.us", "zoomgov.com", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com",
        "whereby.com", "facetime.apple.com", "meet.jit.si", "app.slack.com", "around.co", "gather.town", "discord.com",
    ]

    public static func find(in texts: [String?]) -> URL? {
        for text in texts.compactMap({ $0 }) {
            for match in text.matches(of: /https?:\/\/[^\s<>"'\)\]]+/) {
                // The end of a sentence is not part of the address.
                let address = String(match.output).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?"))
                guard let url = URL(string: address), let host = url.host()?.lowercased() else { continue }
                if hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return url }
            }
        }
        return nil
    }
}
