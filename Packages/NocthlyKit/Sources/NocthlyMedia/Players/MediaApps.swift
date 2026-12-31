import Foundation
import NocthlyCore

/// What is known about apps by their bundle identifier.
enum MediaApps {
    /// The app the person sees. Safari plays through a process of WebKit, and others may play through one of their own.
    static func visible(bundleID: String?, parentID: String?) -> String? {
        if let parentID, !parentID.isEmpty { return parentID }
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if bundleID.hasPrefix("com.apple.WebKit.") { return "com.apple.Safari" }
        let parts = bundleID.split(separator: ".")
        guard let helper = parts.firstIndex(where: { $0.lowercased() == "helper" }), helper > 1 else { return bundleID }
        return parts[..<helper].joined(separator: ".")
    }

    /// A sound of macOS is nothing that plays.
    static func isSystemSound(_ id: String) -> Bool {
        isOne(id, of: [
            "com.apple.systemsoundserverd", "com.apple.loginwindow", "com.apple.notificationcenterui", "com.apple.UserNotificationCenter",
            "com.apple.controlcenter", "com.apple.systempreferences", "com.apple.SpeechSynthesis", "com.apple.VoiceOver",
            "com.apple.screencaptureui",
        ])
    }

    static func isBrowser(_ id: String) -> Bool { isOne(id, of: browsers) }
    static func isVideoPlayer(_ id: String) -> Bool { isOne(id, of: videoPlayers) }
    static func isPodcastPlayer(_ id: String) -> Bool { isOne(id, of: podcastPlayers) }

    /// - Parameters:
    ///   - type: What the app says it is. Browsers other than Safari say nothing, and some players say video for a song.
    ///   - shape: Width by height of the picture, when there is one.
    ///   - usual: What the same app played last. A guess until the picture arrives, so that the player does not change shape.
    static func kind(of id: String, type: String?, shape: Double?, usual: NowPlaying.Kind?) -> NowPlaying.Kind {
        let type = type?.lowercased() ?? ""
        if isPodcastPlayer(id) || type.contains("podcast") || type.contains("audiobook") { return .podcast }
        let isVideo = type.contains("video") || type.contains("movie") || type.contains("tvshow")
        let showsVideo = isBrowser(id) || isVideoPlayer(id)
        // The cover of a record is a square, wherever it plays. A frame is not.
        if let shape { return (0.8...1.25).contains(shape) || !(isVideo || showsVideo) ? .music : .video }
        if isVideo { return .video }
        guard showsVideo, !type.contains("audio"), !type.contains("music") else { return .music }
        return usual == .music ? .music : .video
    }

    /// Players to offer when nothing plays, in this order.
    static let players: [MediaPlayerApp] = [
        MediaPlayerApp(id: "com.apple.Music", name: "Music"),
        MediaPlayerApp(id: "com.spotify.client", name: "Spotify"),
        MediaPlayerApp(id: "com.apple.podcasts", name: "Podcasts"),
        MediaPlayerApp(id: "com.apple.TV", name: "TV"),
        MediaPlayerApp(id: "com.tidal.desktop", name: "TIDAL"),
        MediaPlayerApp(id: "com.deezer.deezer-desktop", name: "Deezer"),
        MediaPlayerApp(id: "com.amazon.music", name: "Amazon Music"),
        MediaPlayerApp(id: "com.qobuz.desktop", name: "Qobuz"),
        MediaPlayerApp(id: "au.com.shiftyjelly.PocketCasts", name: "Pocket Casts"),
        MediaPlayerApp(id: "tv.plex.plexamp", name: "Plexamp"),
        MediaPlayerApp(id: "com.roon.Roon", name: "Roon"),
        MediaPlayerApp(id: "com.swinsian.Swinsian", name: "Swinsian"),
        MediaPlayerApp(id: "com.coppertino.Vox", name: "VOX"),
        MediaPlayerApp(id: "com.foobar2000.mac", name: "foobar2000"),
        MediaPlayerApp(id: "com.colliderli.iina", name: "IINA"),
        MediaPlayerApp(id: "org.videolan.vlc", name: "VLC"),
    ]

    /// For an app that cannot be found any more.
    static func fallbackName(of id: String) -> String {
        players.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }?.name ?? id.split(separator: ".").last.map(String.init) ?? id
    }

    private static let browsers = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.google.Chrome", "org.chromium.Chromium", "com.microsoft.edgemac",
        "com.brave.Browser", "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
        "company.thebrowser.Browser", "company.thebrowser.dia", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
        "com.operasoftware.OperaGX", "com.kagi.kagimacOS", "app.zen-browser.zen", "com.openai.atlas", "ai.perplexity.comet",
        "com.duckduckgo.macos.browser", "io.gitlab.librewolf-community.librewolf", "net.waterfox.waterfox",
        "org.torproject.torbrowser",
    ]
    private static let videoPlayers = [
        "com.apple.TV", "com.apple.QuickTimePlayerX", "com.colliderli.iina", "org.videolan.vlc", "io.mpv", "com.movist.MovistPro",
        "com.Eltima.ElmediaPlayer", "com.smartcodeltd.stremio", "tv.jellyfin.player",
    ]
    private static let podcastPlayers = ["com.apple.podcasts", "au.com.shiftyjelly.PocketCasts"]

    /// Also a variant of one, such as a beta or a page kept as an app: `com.google.Chrome.beta`.
    private static func isOne(_ id: String, of known: [String]) -> Bool {
        let id = id.lowercased()
        return known.contains {
            let known = $0.lowercased()
            return id == known || id.hasPrefix(known + ".")
        }
    }
}
