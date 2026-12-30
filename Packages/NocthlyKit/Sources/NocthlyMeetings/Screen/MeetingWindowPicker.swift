import Foundation
import NocthlyCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Chooses what to capture: the meeting's window, or the display when the user is the one sharing.
enum MeetingWindowPicker {
    /// - Parameter isAutomatic: without a person asking, a browser window is only captured while it shows the meeting.
    static func target(
        in windows: [CapturableWindow], bundleID: String?, title: String?, isAutomatic: Bool,
        display: (CGRect?) -> UInt32?
    ) -> CaptureTarget? {
        if let bar = windows.first(where: isSharingBar) {
            return display(bar.frame).map { .display(id: $0) }
        }
        let candidates = windows.filter { window in
            guard window.frame.width >= 280, window.frame.height >= 180 else { return false }
            guard let bundleID else { return apps.contains(window.bundleID) || looksLikeMeeting(window.title) }
            return window.bundleID == bundleID || window.bundleID.hasPrefix(bundleID + ".")
        }
        let scored = candidates.map { window in
            var score = 0
            if let title, !title.isEmpty, ContentWords(window.title).similarity(to: ContentWords(title)) >= 0.5 { score += 2 }
            if looksLikeMeeting(window.title) { score += 1 }
            let area = Double(window.frame.width) * Double(window.frame.height)
            return (window: window, score: score, area: area)
        }
        guard let best = scored.max(by: { $0.score == $1.score ? $0.area < $1.area : $0.score < $1.score }) else {
            // Nothing to recognise: a person who asked for an image gets the whole screen.
            return isAutomatic || bundleID != nil ? nil : display(nil).map { .display(id: $0) }
        }
        if isAutomatic, best.score == 0, !apps.contains(best.window.bundleID) { return nil }
        return .window(id: best.window.id)
    }

    /// Apps whose windows are the meeting. In everything else, such as a browser, the title has to say so.
    private static let apps: Set<String> = [
        "us.zoom.xos", "com.microsoft.teams", "com.microsoft.teams2", "com.apple.FaceTime", "com.cisco.webexmeetingsapp",
        "Cisco-Systems.Spark", "com.logmein.GoToMeeting", "com.hnc.Discord", "com.skype.skype", "net.whatsapp.WhatsApp",
        "com.bluejeansnet.Blue", "org.jitsi.jitsi-meet", "ru.keepcoder.Telegram",
    ]

    private static func looksLikeMeeting(_ title: String) -> Bool {
        let title = SpeechText.fold(title)
        return [
            "zoom meeting", "reuniao zoom", "google meet", "meet - ", "meet – ", "meet.google", "microsoft teams", "webex", "whereby",
            "jitsi", "huddle", "around.co", "gather.town", "facetime", "meeting |", "reuniao |",
        ].contains { title.contains($0) }
    }

    /// The bars that Zoom, Teams and the browsers show while the user shares a screen.
    private static func isSharingBar(_ window: CapturableWindow) -> Bool {
        let title = SpeechText.fold(window.title)
        return [
            "zoom share toolbar", "zoom share statusbar", "sharing control bar", "barra de controle de compartilhamento",
            "is sharing your screen", "is sharing a window", "esta compartilhando sua tela", "esta compartilhando uma janela",
            "esta compartilhando a sua tela",
        ].contains { title.contains($0) }
    }
}
