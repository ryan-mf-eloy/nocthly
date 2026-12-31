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
            // In a browser, the document about the meeting is one tab away from the meeting and has the same name.
            let isCallApp = callApps.contains(window.bundleID), page = isCallApp ? nil : page(window.title)
            guard isCallApp || page != nil else { return nil }
            let isShare = isCallApp && saysShare(window.title), isMeeting = isCallApp ? saysMeeting(window.title) : page == .meeting
            let isSubject = !subject.isEmpty && !channelApps.contains(window.bundleID) && Self.subject(window.title).similarity(to: subject) >= 0.5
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

    /// Those and the ones that give a call a window of its own.
    private static let callApps = callWindows.union(["us.zoom.xos", "com.tinyspeck.slackmacgap"])

    /// The call is named after the channel, and so is the window with its messages.
    private static let channelApps: Set<String> = ["com.hnc.Discord", "com.tinyspeck.slackmacgap"]

    /// Those and the ones whose other windows are private conversations: only looked at when the person asks.
    private static let meetingApps = callWindows.union(["us.zoom.xos", "net.whatsapp.WhatsApp", "ru.keepcoder.Telegram"])

    private static func saysMeeting(_ title: String) -> Bool {
        let title = SpeechText.fold(title)
        if title.contains("microsoft teams"), ["meeting |", "reuniao |", "meeting with ", "reuniao com "].contains(where: title.contains) { return true }
        return [
            "zoom meeting", "zoom webinar", "reuniao zoom", "reuniao do zoom", "google meet", "meet - ", "meet – ", "meet.google", "whereby",
            "jitsi", "huddle", "around.co", "gather.town", "webex meeting", "reuniao webex",
        ].contains { title.contains($0) }
    }

    private enum Page {
        /// Its title is the one of a call.
        case meeting
        /// Of a service that has other pages. It is the call when it also has its name.
        case service
    }

    /// Any page may mention a service, such as the message with the invitation. The one of a call has it as a whole part
    /// of its title: "Meet – Weekly", "Weekly | Microsoft Teams".
    private static func page(_ title: String) -> Page? {
        let parts = SpeechText.fold(SpeechText.tidy(title)).replacing(/\s+[|–—·•-]\s+|:\s+/, with: "\n").split(separator: "\n").map(String.init)
        guard parts.allSatisfy({ !otherPages.contains($0) && !$0.contains("@") && !$0.hasSuffix(" mail") }) else { return nil }
        if parts.contains(where: { meetingPages.contains($0) || $0.hasPrefix("meet.google.com") || $0.hasPrefix("huddle ") }) { return .meeting }
        return parts.contains(where: servicePages.contains) ? .service : nil
    }

    private static let meetingPages: Set<String> = [
        "meet", "google meet", "zoom meeting", "zoom webinar", "reuniao zoom", "reuniao do zoom", "whereby", "jitsi meet", "huddle", "gather",
        "around", "webex meeting", "webex meetings", "reuniao webex",
    ]
    private static let servicePages: Set<String> = ["microsoft teams", "zoom", "webex", "cisco webex", "cisco webex meetings"]
    /// Where a message or a document can have exactly one of those names.
    private static let otherPages: Set<String> = [
        "gmail", "outlook", "mail", "inbox", "google docs", "google sheets", "google slides", "google drive", "google calendar", "google agenda",
        "documentos google", "planilhas google", "apresentacoes google", "youtube", "notion", "figma",
    ]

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
        ].contains { title.contains($0) } || browserBars.contains(where: title.contains)
    }

    /// "meet.google.com is sharing your screen" in other languages, as Chromium writes it in the bar that every browser
    /// made from it shows (chrome/app/resources/generated_resources_*.xtb).
    private static let browserBars = [
        "partage votre écran", "Votre écran est partagé par", "partage une fenêtre",
        "hat deinen Bildschirm freigegeben", "teilt Bildschirm und Audio", "hat ein Fenster geteilt", "teilt ein Fenster",
        "condividendo il tuo schermo", "condivide l'audio e il tuo schermo", "condividendo una finestra",
        "deelt je scherm", "deelt een venster", "udostępnia Twój ekran", "udostępnia ekran", "udostępnia okno",
        "delar din skärm", "delar skärmen och ljudet", "delar ett fönster",
        "ekranınızı paylaşıyor", "ekranınızı ve sesinizi paylaşıyor", "bir pencereyi paylaşıyor", "bir pencere ve ses paylaşıyor",
        "предоставлен доступ к вашему экрану", "предоставило доступ к экрану", "демонстрирует окно",
        "が画面を共有しています", "が画面と音声を共有しています", "がウィンドウを共有しています", "がウィンドウと音声を共有しています",
        "내 화면을 공유하는 중", "내 화면과 오디오를 공유하는 중", "창을 공유합니다", "창과 오디오를 공유하고",
        "正在共享您的屏幕", "正在分享窗口", "正在共用你的畫面", "正在共用您的畫面", "正在分享視窗",
    ].map(SpeechText.fold)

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
