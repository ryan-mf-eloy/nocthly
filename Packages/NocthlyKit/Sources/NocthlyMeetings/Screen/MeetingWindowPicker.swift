import Foundation
import NocthlyCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Finds the meeting among the windows of the Mac.
enum MeetingWindowPicker {
    /// A window that may show what is being shared.
    struct Candidate: Hashable, Sendable {
        var id: UInt32
        /// Its title says that it is the meeting. Other windows of the same app can be chats or an agenda.
        var isCertain: Bool
        /// Its title says that it is a shared screen.
        var isShare = false
        /// Other windows are over all of it, and its app may have stopped drawing it.
        var isCovered = false
    }

    enum Sight: Hashable, Sendable {
        /// The person is sharing. Nothing of theirs is ever kept.
        case own
        /// Most likely first. Zoom has two with the same name on two displays.
        case windows([Candidate])
        /// Minimised, or on another Space.
        case hidden
        case none
    }

    // MARK: By itself

    /// - Parameters:
    ///   - windows: every one, those on screen front to back.
    ///   - title: the subject of the call, without the name of the app.
    static func sight(in windows: [WindowSnapshot], bundleID: String?, title: String?) -> Sight {
        let visible = windows.filter(\.isOnScreen)
        if visible.contains(where: isSharingBar) { return .own }
        let subject = subject(title ?? "")
        func rank(_ window: WindowSnapshot) -> (candidate: Candidate, score: Int)? {
            guard window.layer == 0, window.frame.width >= 480, window.frame.height >= 300, belongs(window, to: bundleID) else { return nil }
            let isShare = saysShare(window.title), isMeeting = saysMeeting(window.title)
            let isSubject = !subject.isEmpty && Self.subject(window.title).similarity(to: subject) >= 0.5
            guard !isElsewhere(window.title) || isShare else { return nil }
            guard isShare || isMeeting || isSubject || callWindows.contains(window.bundleID) else { return nil }
            return (Candidate(id: window.id, isCertain: isMeeting || isSubject, isShare: isShare), (isShare ? 4 : 0) + (isSubject ? 2 : 0) + (isMeeting ? 1 : 0))
        }
        let ranked = visible.enumerated().compactMap { index, window in
            rank(window).map { found in
                var candidate = found.candidate
                candidate.isCovered = isCovered(window, by: visible[..<index])
                return (candidate: candidate, score: found.score, area: window.frame.width * window.frame.height)
            }
        }.sorted { ($0.score, $0.area) > ($1.score, $1.area) }
        guard let best = ranked.first else {
            return windows.contains { !$0.isOnScreen && (rank($0)?.candidate.isCertain ?? false) } ? .hidden : .none
        }
        return .windows(ranked.prefix(2).filter { $0.score == best.score }.map(\.candidate))
    }

    // MARK: On request

    /// The meeting's window, the display when the person is the one sharing, or the display when nothing is recognised.
    static func target(
        in windows: [WindowSnapshot], bundleID: String?, title: String?, display: (CGRect?) -> UInt32?
    ) -> CaptureTarget? {
        let visible = windows.filter(\.isOnScreen)
        if let bar = visible.first(where: isSharingBar) { return display(bar.frame).map { .display(id: $0) } }
        let subject = subject(title ?? "")
        let scored = visible.compactMap { window -> (id: UInt32, score: Int, area: CGFloat)? in
            guard window.layer == 0, window.frame.width >= 280, window.frame.height >= 180, belongs(window, to: bundleID) else { return nil }
            guard bundleID != nil || meetingApps.contains(window.bundleID) || saysMeeting(window.title) || saysTeams(window.title) else { return nil }
            let isSubject = !subject.isEmpty && Self.subject(window.title).similarity(to: subject) >= 0.5
            let score = (saysShare(window.title) ? 4 : 0) + (isSubject ? 2 : 0) + (saysMeeting(window.title) ? 1 : 0) - (isElsewhere(window.title) ? 1 : 0)
            return (window.id, score, window.frame.width * window.frame.height)
        }
        if let best = scored.max(by: { ($0.score, $0.area) < ($1.score, $1.area) }) { return .window(id: best.id) }
        return bundleID == nil ? display(nil).map { .display(id: $0) } : nil
    }

    // MARK: Titles

    private static func belongs(_ window: WindowSnapshot, to bundleID: String?) -> Bool {
        guard let bundleID else { return true }
        return window.bundleID == bundleID || window.bundleID.hasPrefix(bundleID + ".")
    }

    /// Apps with one window for calls and for everything else. The picture has to show the buttons of a call.
    private static let callWindows: Set<String> = [
        "com.microsoft.teams", "com.microsoft.teams2", "com.apple.FaceTime", "com.cisco.webexmeetingsapp", "Cisco-Systems.Spark",
        "com.logmein.GoToMeeting", "com.hnc.Discord", "com.skype.skype", "com.bluejeansnet.Blue", "org.jitsi.jitsi-meet",
    ]

    /// Those and the ones whose other windows are private conversations: only looked at when the person asks.
    private static let meetingApps = callWindows.union(["us.zoom.xos", "net.whatsapp.WhatsApp", "ru.keepcoder.Telegram"])

    private static func saysMeeting(_ title: String) -> Bool {
        let title = SpeechText.fold(title)
        return [
            "zoom meeting", "zoom webinar", "reuniao zoom", "reuniao do zoom", "google meet", "meet - ", "meet – ", "meet.google", "whereby",
            "jitsi", "huddle", "around.co", "gather.town", "webex meeting", "reuniao webex", "meeting |", "reuniao |", "meeting with ", "reuniao com ",
        ].contains { title.contains($0) }
    }

    private static func saysTeams(_ title: String) -> Bool { SpeechText.fold(title).contains("microsoft teams") }

    /// Shared screens that an app shows in a window of their own.
    private static func saysShare(_ title: String) -> Bool {
        let title = SpeechText.fold(title)
        return ["shared content", "conteudo compartilhado", "screen share", "s screen", "tela de "].contains { title.contains($0) }
    }

    /// The other places of a meeting app: messages, agenda, contacts. "Chat | Ana | Microsoft Teams".
    private static func isElsewhere(_ title: String) -> Bool {
        let title = SpeechText.fold(SpeechText.tidy(title))
        if ["zoom", "zoom workplace", "webex", "facetime", "discord", "skype"].contains(title) { return true }
        if title.hasPrefix("zoom -") || title.hasPrefix("zoom workplace") { return true }
        guard title.contains("microsoft teams"), let place = title.split(separator: "|").first else { return false }
        return [
            "microsoft teams", "activity", "atividade", "chat", "bate-papo", "teams", "equipes", "calendar", "calendario", "calls", "chamadas",
            "files", "arquivos", "onedrive", "apps", "aplicativos", "copilot", "people", "pessoas", "help", "ajuda", "settings", "configuracoes",
        ].contains(place.trimmingCharacters(in: .whitespaces))
    }

    /// The bars that Zoom, Teams and the browsers show while the person shares a screen.
    private static func isSharingBar(_ window: WindowSnapshot) -> Bool {
        let title = SpeechText.fold(window.title)
        return [
            "zoom share toolbar", "zoom share statusbar", "sharing control bar", "barra de controle de compartilhamento",
            "is sharing your screen", "is sharing a window", "esta compartilhando sua tela", "esta compartilhando uma janela",
            "esta compartilhando a sua tela", "esta compartiendo tu pantalla", "esta compartiendo una ventana",
        ].contains { title.contains($0) }
    }

    /// Words that tell one meeting from another. "Zoom meeting" says nothing about "Zoom Workplace".
    private static func subject(_ title: String) -> ContentWords {
        let words = title.split { !$0.isLetter && !$0.isNumber }.filter { !commonWords.contains(SpeechText.fold($0)) }
        return ContentWords(words.joined(separator: " "))
    }

    private static let commonWords: Set<String> = [
        "zoom", "microsoft", "teams", "google", "meet", "webex", "facetime", "meeting", "reuniao", "call", "chamada", "chrome", "safari", "edge",
        "workplace", "video", "app",
    ]

    /// Whether the windows in front leave nothing of it to see.
    private static func isCovered(_ window: WindowSnapshot, by front: ArraySlice<WindowSnapshot>) -> Bool {
        let covers = front.filter { $0.layer == 0 && $0.frame.intersects(window.frame) }.map(\.frame)
        guard !covers.isEmpty else { return false }
        let steps = 8
        return (0..<steps).allSatisfy { row in
            (0..<steps).allSatisfy { column in
                let point = CGPoint(
                    x: window.frame.minX + (CGFloat(column) + 0.5) * window.frame.width / CGFloat(steps),
                    y: window.frame.minY + (CGFloat(row) + 0.5) * window.frame.height / CGFloat(steps)
                )
                return covers.contains { $0.contains(point) }
            }
        }
    }
}
