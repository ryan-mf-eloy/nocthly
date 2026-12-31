import Foundation

/// Where a call happens, told by its link.
nonisolated struct CallService: Hashable, Sendable {
    /// In the catalog, for its mark.
    var id: String
    var name: String

    private static let hosts: [(host: String, service: CallService)] = [
        ("zoom.us", CallService(id: "zoom", name: "Zoom")),
        ("zoomgov.com", CallService(id: "zoom", name: "Zoom")),
        ("meet.google.com", CallService(id: "google-meet", name: "Google Meet")),
        ("teams.microsoft.com", CallService(id: "teams", name: "Microsoft Teams")),
        ("teams.live.com", CallService(id: "teams", name: "Microsoft Teams")),
        ("slack.com", CallService(id: "slack", name: "Slack")),
        ("discord.com", CallService(id: "discord", name: "Discord")),
    ]

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    /// `nil` for a service without a mark in the app.
    init?(link: URL) {
        guard let host = link.host()?.lowercased(),
              let known = Self.hosts.first(where: { host == $0.host || host.hasSuffix("." + $0.host) }) else { return nil }
        self = known.service
    }
}
