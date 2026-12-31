import NocthlyCore
import Testing
@testable import NocthlyMedia

@Suite struct MediaAppsTests {
    @Test(arguments: [
        ("com.apple.WebKit.GPU", "com.apple.Safari", "com.apple.Safari"),
        ("com.apple.WebKit.GPU", "com.kagi.kagimacOS", "com.kagi.kagimacOS"),
        ("com.apple.WebKit.GPU", nil, "com.apple.Safari"),
        ("com.google.Chrome", nil, "com.google.Chrome"),
        ("com.google.Chrome.helper.renderer", nil, "com.google.Chrome"),
        ("com.spotify.client.helper", "", "com.spotify.client"),
        ("com.helper.player", nil, "com.helper.player"),
    ] as [(String, String?, String)])
    func theAppThePersonSees(bundleID: String, parentID: String?, visible: String) {
        #expect(MediaApps.visible(bundleID: bundleID, parentID: parentID) == visible)
    }

    @Test func noAppIsNoApp() { #expect(MediaApps.visible(bundleID: nil, parentID: nil) == nil) }

    private struct Case: CustomTestStringConvertible {
        var app: String, type: String?, shape: Double?, usual: NowPlaying.Kind?, kind: NowPlaying.Kind
        init(_ app: String, _ type: String?, _ shape: Double?, after usual: NowPlaying.Kind? = nil, _ kind: NowPlaying.Kind) {
            (self.app, self.type, self.shape, self.usual, self.kind) = (app, type, shape, usual, kind)
        }
        var testDescription: String { "\(app) \(type ?? "-") \(shape.map { "\($0)" } ?? "-") → \(kind)" }
    }

    private static let cases = [
        Case("com.apple.Music", "MRMediaRemoteMediaTypeMusic", 1, .music),
        Case("com.spotify.client", "kMRMediaRemoteNowPlayingInfoTypeAudio", nil, .music),
        // A wide picture in an app for music is still a song.
        Case("com.spotify.client", "kMRMediaRemoteNowPlayingInfoTypeAudio", 1.78, .music),
        Case("com.google.Chrome", nil, 1.78, .video),
        Case("com.google.Chrome.beta", nil, 1.33, .video),
        Case("company.thebrowser.Browser", nil, 1, .music),
        Case("com.google.Chrome", nil, nil, .video),
        Case("com.google.Chrome", nil, nil, after: .music, .music),
        Case("com.apple.Safari", "kMRMediaRemoteNowPlayingInfoTypeAudio", nil, .music),
        Case("com.apple.Safari", "kMRMediaRemoteNowPlayingInfoTypeVideo", nil, .video),
        // A song on a page that plays it as a video.
        Case("com.apple.Safari", "kMRMediaRemoteNowPlayingInfoTypeVideo", 1, .music),
        // IINA says video for an audio file too.
        Case("com.colliderli.iina", "kMRMediaRemoteNowPlayingInfoTypeVideo", 1, .music),
        Case("com.colliderli.iina", "kMRMediaRemoteNowPlayingInfoTypeVideo", 1.78, .video),
        Case("org.videolan.vlc", nil, 0.56, .video),
        Case("com.example.unknown", "kMRMediaRemoteNowPlayingInfoTypeVideo", 1.78, .video),
        Case("com.example.unknown", nil, 1.78, .music),
        Case("com.apple.podcasts", nil, 1, .podcast),
        Case("com.example.unknown", "MRMediaRemoteMediaTypePodcast", 1, .podcast),
    ]

    @Test(arguments: cases) private func whatItIs(_ it: Case) {
        #expect(MediaApps.kind(of: it.app, type: it.type, shape: it.shape, usual: it.usual) == it.kind)
    }

    @Test func aNameForAnAppThatIsGone() {
        #expect(MediaApps.fallbackName(of: "com.spotify.client") == "Spotify")
        #expect(MediaApps.fallbackName(of: "com.example.Player") == "Player")
    }
}
