import Foundation
import NocthlyCore
import Testing
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import NocthlyMeetings

private func window(
    _ id: UInt32, _ title: String, _ bundleID: String, x: Double = 0, width: Double = 1200, height: Double = 800, isOnScreen: Bool = true, layer: Int = 0
) -> WindowSnapshot {
    WindowSnapshot(
        id: id, title: title, bundleID: bundleID, frame: CGRect(x: x, y: 0, width: width, height: height), isOnScreen: isOnScreen, layer: layer
    )
}

struct MeetingWindowPickerTests {
    private let zoom = "us.zoom.xos", chrome = "com.google.Chrome", teams = "com.microsoft.teams2"

    private func sight(_ windows: [WindowSnapshot], _ bundleID: String?, title: String? = nil) -> MeetingWindowPicker.Sight {
        MeetingWindowPicker.sight(in: windows, bundleID: bundleID, title: title)
    }
    private func ids(_ sight: MeetingWindowPicker.Sight) -> [UInt32] {
        if case .windows(let found) = sight { found.map(\.id) } else { [] }
    }

    @Test func prefersTheMeetingOverTheHomeWindow() {
        let windows = [window(1, "Zoom Workplace", zoom, width: 1600), window(2, "Zoom Meeting", zoom), window(3, "Notas", "app")]
        #expect(ids(sight(windows, zoom)) == [2])
        #expect(sight([windows[0]], zoom) == .none)
    }

    @Test func bothDisplaysOfZoomCount() {
        let windows = [window(1, "Zoom Meeting", zoom, width: 900), window(2, "Zoom Meeting", zoom, x: 2000)]
        #expect(ids(sight(windows, zoom)) == [2, 1])
        // A window that says it is the share leaves the other one alone.
        #expect(sight(windows + [window(3, "Marina's screen", zoom, x: 4000)], zoom) == .windows([.init(id: 3, isCertain: false, isShare: true)]))
    }

    @Test func aBrowserIsOnlyLookedAtWhileItShowsTheMeeting() {
        let bank = [window(1, "Meu banco", chrome)]
        #expect(sight(bank, chrome, title: "Meet: Revisão de lançamento") == .none)
        let meet = bank + [window(2, "Meet – Revisão de lançamento", chrome, width: 900)]
        #expect(ids(sight(meet, chrome, title: "Revisão de lançamento")) == [2])
        #expect(ids(sight([window(3, "Revisão de lançamento - Whereby", chrome)], chrome, title: "Revisão de lançamento")) == [3])
        // The name of the app is not the subject.
        #expect(sight([window(4, "Zoom Meeting plans and prices", "com.apple.Safari")], chrome) == .none)
        #expect(sight([window(5, "Reunião de pais", chrome)], chrome, title: "Reunião no Google Meet") == .none)
    }

    /// One tab away from the meeting there is often its own document, with the same name.
    @Test(arguments: [
        "Revisão da beta - Google Docs", "Revisão da beta – Figma", "Invitation: Revisão da beta - ana@example.com - Gmail", "Revisão da beta",
        "Zoom Meeting - ana@example.com - Example Mail", "Como gravar no Google Meet: um guia", "Reunião com fornecedores - Google Docs",
        "Meeting with Ana - Notion", "Settings screen – Figma", "Tela de login – Figma",
    ])
    func thePersonsOwnPagesAreNotTheMeeting(title: String) {
        for bundleID in [chrome, nil] {
            #expect(sight([window(1, title, chrome)], bundleID, title: "Revisão da beta") == .none)
        }
        #expect(sight([window(1, title, "com.apple.iWork.Keynote")], nil, title: "Revisão da beta") == .none)
    }

    @Test(arguments: [
        "Meet – Revisão da beta", "Meet - abc-defg-hij - Google Chrome", "Revisão da beta - Google Meet", "Revisão da beta | Microsoft Teams",
        "Revisão da beta - Zoom", "Zoom Meeting",
    ])
    func thePageOfTheMeetingIs(title: String) {
        for bundleID in [chrome, nil] {
            #expect(sight([window(1, title, chrome)], bundleID, title: "Revisão da beta") == .windows([.init(id: 1, isCertain: true)]))
        }
    }

    @Test func aChannelIsNotTheCallNamedAfterIt() {
        let discord = "com.hnc.Discord", slack = "com.tinyspeck.slackmacgap"
        #expect(sight([window(1, "#general | Equipe - Discord", discord)], discord, title: "#general") == .windows([.init(id: 1, isCertain: false)]))
        #expect(sight([window(1, "general (Channel) - Equipe - Slack", slack)], slack, title: "general (Channel)") == .none)
        #expect(ids(sight([window(1, "Huddle with Ana - Equipe - Slack", slack)], slack)) == [1])
    }

    @Test func messagesAndAgendaAreNotTheMeeting() {
        for title in ["Chat | Ana Souza | Microsoft Teams", "Calendário | Microsoft Teams", "Microsoft Teams"] {
            #expect(sight([window(1, title, teams)], teams, title: "Ana Souza") == .none)
        }
        #expect(sight([window(1, "Weekly | Microsoft Teams", teams)], teams) == .windows([.init(id: 1, isCertain: false)]))
        #expect(sight([window(1, "Weekly | Microsoft Teams", teams)], teams, title: "Weekly") == .windows([.init(id: 1, isCertain: true)]))
        #expect(sight([window(1, "Família", "net.whatsapp.WhatsApp")], "net.whatsapp.WhatsApp") == .none)
    }

    @Test func theOwnShareIsNeverLookedAt() {
        let bars = [
            window(9, "zoom share toolbar window", zoom, width: 400, height: 40, layer: 25),
            window(9, "meet.google.com está compartilhando sua tela.", chrome, width: 500, height: 40, layer: 3),
        ]
        for bar in bars { #expect(sight([window(1, "Zoom Meeting", zoom), bar], zoom) == .own) }
        // Kept hidden by its app between two shares.
        let old = window(9, "zoom share toolbar window", zoom, width: 400, height: 40, isOnScreen: false)
        #expect(ids(sight([window(1, "Zoom Meeting", zoom), old], zoom)) == [1])
    }

    @Test func aHiddenWindowWaits() {
        #expect(sight([window(1, "Zoom Meeting", zoom, isOnScreen: false)], zoom) == .hidden)
        #expect(sight([window(1, "Meu banco", chrome, isOnScreen: false)], chrome) == .none)
    }

    @Test func knowsWhenNothingOfItShows() {
        func isCovered(_ front: [WindowSnapshot]) -> Bool? {
            guard case .windows(let found) = sight(front + [window(1, "Zoom Meeting", zoom)], zoom) else { return nil }
            return found.first?.isCovered
        }
        #expect(isCovered([window(2, "Notas", "app")]) == true)
        #expect(isCovered([window(2, "Notas", "app", width: 600), window(3, "Mail", "mail", x: 600)]) == true)
        #expect(isCovered([window(2, "Notas", "app", width: 900)]) == false)
        #expect(isCovered([window(2, "", "overlay", layer: 25)]) == false)
        #expect(isCovered([]) == false)
    }

    // MARK: On request

    private func target(_ windows: [WindowSnapshot], _ bundleID: String?, title: String? = nil) -> CaptureTarget? {
        MeetingWindowPicker.target(in: windows, bundleID: bundleID, title: title) { $0 == nil ? 1 : 2 }
    }

    @Test func whoAsksGetsMore() {
        #expect(target([window(1, "Meu banco", chrome)], chrome, title: "Meet: Revisão") == .window(id: 1))
        #expect(target([window(1, "Zoom Workplace", zoom, width: 1600), window(2, "Zoom Meeting", zoom)], zoom) == .window(id: 2))
        #expect(target([window(1, "Zoom Meeting", zoom), window(2, "zoom share toolbar window", zoom, width: 400, height: 40, layer: 9)], zoom) == .display(id: 2))
        #expect(target([window(1, "Planilha", "com.apple.Numbers"), window(2, "Weekly", teams)], nil) == .window(id: 2))
        #expect(target([window(1, "Planilha", "com.apple.Numbers")], nil) == .display(id: 1))
        #expect(target([], zoom) == nil)
    }
}

struct ShareWordsTests {
    /// What Google Meet and Chromium show in each language.
    @Test(arguments: [
        "Vous êtes en train de présenter", "Sie präsentieren", "Stai presentando", "Je presenteert nu", "Prezentujesz swój ekran",
        "Du presenterar", "Ekranınızı gösteriyorsunuz", "Ваш экран виден другим участникам", "あなたの画面が共有されています",
        "본인이 발표 중입니다", "你正在向所有人展示", "Arrêter le partage", "停止分享",
    ]) func theOwnShareIsKnownInOtherLanguages(words: String) {
        #expect(ShareWords("Marina 10:42\n\(words)\nTheo").saysPersonShares)
    }

    @Test(arguments: [
        "Votre écran est partagé par le biais de l'application meet.google.com.", "meet.google.com hat deinen Bildschirm freigegeben.",
        "meet.google.com sta condividendo il tuo schermo.", "meet.google.com deelt je scherm.", "Aplikacja meet.google.com udostępnia Twój ekran.",
        "meet.google.com delar din skärm.", "meet.google.com ekranınızı paylaşıyor.", "Приложению meet.google.com предоставлен доступ к вашему экрану.",
        "meet.google.com が画面を共有しています。", "meet.google.com에서 내 화면을 공유하는 중입니다.", "meet.google.com正在共享您的屏幕。",
    ]) func theBarOfTheBrowserIsKnownInOtherLanguages(title: String) {
        let bar = WindowSnapshot(id: 9, title: title, bundleID: "com.google.Chrome", frame: CGRect(x: 0, y: 0, width: 400, height: 40), layer: 25)
        let call = WindowSnapshot(id: 1, title: "Meet – Semanal", bundleID: "com.google.Chrome", frame: CGRect(x: 0, y: 0, width: 1200, height: 800))
        #expect(MeetingWindowPicker.sight(in: [bar, call], bundleID: "com.google.Chrome", title: nil) == .own)
        #expect(MeetingWindowPicker.sight(in: [call], bundleID: "com.google.Chrome", title: nil) != .own)
    }

    @Test func readsWhoShares() {
        #expect(ShareWords("Marina Alves (Presenting)  10:42").saysSomebodyShares)
        #expect(ShareWords("Marina está apresentando").saysSomebodyShares)
        #expect(ShareWords("You are viewing Theo's screen   View Options").saysSomebodyShares)
        #expect(!ShareWords("Resultados do trimestre").saysSomebodyShares)
        for own in ["You are presenting to everyone", "Você está apresentando para todos", "Stop sharing", "Parar de compartilhar"] {
            #expect(ShareWords(own).saysPersonShares)
            #expect(!ShareWords(own + " Marina is presenting").saysSomebodyShares)
        }
    }

    @Test func knowsTheButtonsOfACall() {
        #expect(ShareWords("Mute  Camera  Share  Leave").showsCallControls)
        #expect(ShareWords("Câmera  Mudo  Compartilhar  Sair").showsCallControls)
        #expect(!ShareWords("Sair da conta e editar o perfil").showsCallControls)
    }

    @Test func whatIsInsideThePictureIsNotTheApp() {
        let chat = "Ana is sharing the numbers. I have to leave, can you turn on the video?"
        #expect(ShareWords(chat).showsCallControls && ShareWords(chat).saysSomebodyShares)
        let outside = ShareWords("general  Inbox\n" + chat, outside: chat)
        #expect(!outside.showsCallControls && !outside.saysSomebodyShares)
        #expect(ShareWords("Mute  Video  Leave\n" + chat, outside: chat).showsCallControls)
    }

    @Test func namesAndButtonsAreNotContent() {
        #expect(ShareWords.count(in: "Marina Alves  Theo  14:32  Mute  Leave", people: ["Marina Alves", "Theo"]) == 0)
        #expect(ShareWords.count(in: "Receita cresceu 18% contra o plano", people: []) == 5)
    }
}
