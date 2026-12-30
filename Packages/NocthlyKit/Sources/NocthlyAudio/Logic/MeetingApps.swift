/// Apps that hold calls, and the browsers that host them.
struct MeetingApp: Hashable, Sendable {
    enum Signal: Hashable, Sendable {
        /// The microphone alone means a call.
        case microphone
        /// Voice messages use only the microphone, so a call is microphone and sound together.
        case microphoneAndSound
        /// A page may use the microphone for anything; a call is what the browser announces as a peer connection.
        case peerConnection
    }

    var bundleID: String
    var name: String
    var signal: Signal
    /// System processes that carry the app's calls.
    var daemons: [String] = []
    /// Bundle id prefixes of helpers that are not named after the app.
    var helperPrefixes: [String] = []

    func includes(_ bundleID: String) -> Bool {
        AudioProcess.isSameOrHelper(bundleID, of: self.bundleID)
            || daemons.contains(bundleID)
            || helperPrefixes.contains { bundleID.hasPrefix($0) }
    }
}

enum MeetingApps {
    static let native: [MeetingApp] = [
        MeetingApp(bundleID: "us.zoom.xos", name: "Zoom", signal: .microphone, helperPrefixes: ["us.zoom."]),
        MeetingApp(bundleID: "com.microsoft.teams2", name: "Microsoft Teams", signal: .microphone),
        MeetingApp(bundleID: "com.microsoft.teams", name: "Microsoft Teams", signal: .microphone),
        MeetingApp(bundleID: "com.cisco.webexmeetingsapp", name: "Webex", signal: .microphone),
        MeetingApp(bundleID: "com.webex.meetingmanager", name: "Webex", signal: .microphone),
        MeetingApp(bundleID: "Cisco-Systems.Spark", name: "Webex", signal: .microphone),
        MeetingApp(bundleID: "com.logmein.GoToMeeting", name: "GoTo Meeting", signal: .microphone),
        MeetingApp(bundleID: "com.logmein.goto", name: "GoTo", signal: .microphone),
        MeetingApp(bundleID: "com.ringcentral.glip", name: "RingCentral", signal: .microphone),
        MeetingApp(bundleID: "com.tencent.meeting", name: "Tencent Meeting", signal: .microphone),
        MeetingApp(bundleID: "org.jitsi.jitsi-meet", name: "Jitsi Meet", signal: .microphone),
        // The calls run in a daemon that FaceTime and Phone share; nothing tells which of the two it works for.
        MeetingApp(
            bundleID: "com.apple.FaceTime", name: "FaceTime", signal: .microphone, daemons: ["com.apple.avconferenced"]
        ),
        MeetingApp(bundleID: "com.tinyspeck.slackmacgap", name: "Slack", signal: .microphoneAndSound),
        MeetingApp(bundleID: "com.hnc.Discord", name: "Discord", signal: .microphoneAndSound),
        MeetingApp(bundleID: "com.hnc.DiscordPTB", name: "Discord PTB", signal: .microphoneAndSound),
        MeetingApp(bundleID: "com.hnc.DiscordCanary", name: "Discord Canary", signal: .microphoneAndSound),
        MeetingApp(bundleID: "net.whatsapp.WhatsApp", name: "WhatsApp", signal: .microphoneAndSound),
        MeetingApp(bundleID: "ru.keepcoder.Telegram", name: "Telegram", signal: .microphoneAndSound),
        MeetingApp(bundleID: "org.telegram.desktop", name: "Telegram", signal: .microphoneAndSound),
        MeetingApp(bundleID: "org.whispersystems.signal-desktop", name: "Signal", signal: .microphoneAndSound),
        MeetingApp(bundleID: "com.facebook.archon", name: "Messenger", signal: .microphoneAndSound),
        MeetingApp(bundleID: "com.viber.osx", name: "Viber", signal: .microphoneAndSound),
        MeetingApp(bundleID: "com.tencent.xinWeChat", name: "WeChat", signal: .microphoneAndSound),
        MeetingApp(bundleID: "com.electron.lark", name: "Lark", signal: .microphoneAndSound),
        MeetingApp(bundleID: "com.bytedance.macos.feishu", name: "Feishu", signal: .microphoneAndSound),
        MeetingApp(bundleID: "com.alibaba.DingTalkMac", name: "DingTalk", signal: .microphoneAndSound),
    ]

    static let browsers: [MeetingApp] = [
        // Neither announces peer connections, but both release the microphone when the call is left.
        MeetingApp(bundleID: "com.apple.Safari", name: "Safari", signal: .microphone),
        MeetingApp(bundleID: "com.apple.SafariTechnologyPreview", name: "Safari Technology Preview", signal: .microphone),
        MeetingApp(bundleID: "org.mozilla.firefox", name: "Firefox", signal: .microphone),
        MeetingApp(bundleID: "org.mozilla.firefoxdeveloperedition", name: "Firefox Developer Edition", signal: .microphone),
        MeetingApp(bundleID: "org.mozilla.nightly", name: "Firefox Nightly", signal: .microphone),
        MeetingApp(bundleID: "com.google.Chrome", name: "Google Chrome", signal: .peerConnection),
        MeetingApp(bundleID: "com.microsoft.edgemac", name: "Microsoft Edge", signal: .peerConnection),
        MeetingApp(bundleID: "com.brave.Browser", name: "Brave", signal: .peerConnection),
        MeetingApp(bundleID: "company.thebrowser.Browser", name: "Arc", signal: .peerConnection),
        MeetingApp(bundleID: "company.thebrowser.dia", name: "Dia", signal: .peerConnection),
        MeetingApp(bundleID: "com.vivaldi.Vivaldi", name: "Vivaldi", signal: .peerConnection),
        MeetingApp(bundleID: "com.operasoftware.Opera", name: "Opera", signal: .peerConnection),
        MeetingApp(bundleID: "org.chromium.Chromium", name: "Chromium", signal: .peerConnection),
    ]

    /// Dictation, note takers and recorders. They hold the microphone, and some keep a peer connection to their server.
    static let ignored = [
        "app.nocthly", "com.apple.Siri", "com.apple.SpeechRecognitionCore", "com.apple.corespeechd",
        "com.apple.DictationIM", "com.apple.VoiceMemos", "com.apple.QuickTimePlayerX", "com.apple.screencaptureui",
        "com.apple.garageband10", "com.apple.logic10", "com.electron.wispr-flow", "com.superduper.superwhisper",
        "com.prakashjoshipax.VoiceInk", "com.goodsnooze.MacWhisper", "com.openai.chat", "com.anthropic.claudefordesktop",
        "com.granola.app", "ai.krisp.krispMac", "com.loom.desktop", "com.obsproject.obs-studio",
        "com.wearescreenstudio.ScreenStudio", "pl.maketheweb.cleanshotx", "com.elgato.StreamDeck",
        "com.elgato.WaveLink", "com.rogueamoeba.audiohijack",
    ]

    static func isIgnored(_ bundleID: String) -> Bool {
        ignored.contains { AudioProcess.isSameOrHelper(bundleID, of: $0) }
    }

    static func app(for bundleID: String) -> MeetingApp? {
        native.first { $0.includes(bundleID) } ?? browsers.first { $0.includes(bundleID) }
    }

    static func daemons(of bundleID: String) -> [String] {
        native.first { $0.bundleID == bundleID }?.daemons ?? []
    }
}
