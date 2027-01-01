import AppKit
import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyMCP
import NocthlyNotch
import Observation
import SwiftUI
import Testing
@testable import CaptureFeature
@testable import MeetingsFeature
@testable import NocthlyDesign
@testable import NocthlyShell

@MainActor @Suite struct NavigationBarTests {
    /// The bar is its own layer, and nothing in a layer is drawn outside it: without room the names cover the icons.
    @Test func theNameOfAnIconShowsBelowTheIcons() {
        let bar = CGSize(width: 360, height: NTheme.minimumTarget + 8), bubble = CGSize(width: 80, height: 25)
        let icon = CGRect(x: 120, y: 4, width: 32, height: NTheme.minimumTarget)
        let place = PanelPlacement.origin(
            anchor: icon, size: bubble, container: CGSize(width: bar.width, height: bar.height + NavigationBar.roomForNames),
            attachment: .center
        )
        #expect(place.y >= icon.maxY)
        #expect(place.x + bubble.width / 2 == icon.midX)
    }
}

/// The question about a certificate had its buttons outside of the panel on a screen with little in it.
@MainActor @Suite struct QuestionRoomTests {
    private let notch = NotchModel()
    private let room: QuestionRoom

    init() {
        room = QuestionRoom(notch: notch)
        notch.send(.open(.connections))
    }

    @Test func aShortScreenGrowsForTheQuestionAndGoesBack() {
        notch.fitPanel(height: 216)
        room.update(isAsking: true)
        #expect(notch.panelHeight == QuestionRoom.height)
        // The change of height is a reason to look again.
        room.update(isAsking: true)
        room.update(isAsking: false)
        #expect(notch.panelHeight == 216)
    }

    @Test func aTallScreenStaysAsItIs() {
        room.update(isAsking: true)
        #expect(notch.panelHeight == nil)
        notch.fitPanel(height: 500)
        room.update(isAsking: true)
        room.update(isAsking: false)
        #expect(notch.panelHeight == 500)
    }

    @Test func theScreenMayAskForAnotherHeightMeanwhile() {
        notch.fitPanel(height: 216)
        room.update(isAsking: true)
        notch.fitPanel(height: 250)
        room.update(isAsking: true)
        #expect(notch.panelHeight == QuestionRoom.height)
        room.update(isAsking: false)
        #expect(notch.panelHeight == 250)
    }

    @Test func eachScreenGetsItsOwnHeightBack() {
        notch.fitPanel(height: 216)
        room.update(isAsking: true)
        notch.send(.open(.home))
        room.update(isAsking: true)
        #expect(notch.panelHeight == QuestionRoom.height)
        room.update(isAsking: false)
        #expect(notch.panelHeight == nil)
    }

    @Test func aPanelThatClosesKeepsNothing() {
        notch.fitPanel(height: 216)
        room.update(isAsking: true)
        notch.send(.close)
        room.update(isAsking: true)
        notch.send(.open(.connections))
        room.update(isAsking: false)
        #expect(notch.panelHeight == nil)
    }
}

@MainActor @Suite struct ActivityTests {
    private func activity(_ status: LiveMeeting.Status) -> LiveActivity? {
        var live = DemoData.live
        live.status = status
        return ActivityCenter.activity(of: live)
    }

    @Test func aRunningMeetingShowsBesideTheNotch() {
        let expected = LiveActivity.meeting(id: DemoData.live.record.meeting.id, startedAt: DemoData.live.record.meeting.startedAt)
        #expect(activity(.preparing(progress: 0.4)) == expected)
        #expect(activity(.listening) == expected)
        // The person has to notice that nothing is being heard any more.
        #expect(activity(.failed(message: "x")) == expected)
    }

    @Test func anEndedMeetingDoesNot() {
        #expect(activity(.finishing) == nil)
        #expect(ActivityCenter.activity(of: nil) == nil)
    }

    @Test func theNotchFollowsTheMeeting() async throws {
        let foundation = ShellFoundation(settings: SettingsStore(fileURL: nil))
        var services = AppServices.demo()
        services.media = DemoMedia()
        let shell = Shell(foundation, services: services), notch = shell.notch
        shell.activities.start()
        defer { shell.activities.stop() }
        try await until { !notch.state.activities.isEmpty }
        await services.meetingControl.stop()
        try await until { notch.state.activities.isEmpty }
    }
}

@MainActor @Suite struct NoticeTests {
    /// The window of the Mac only comes after the notch said why, and the person pressed the button.
    @Test func itExplainsBeforeTheMacAsks() async throws {
        let drawer = OtherVersion(), desk = SecretsDesk(SecretVault(drawer))
        var services = AppServices.demo()
        services.secretsDesk = desk
        let shell = Shell(ShellFoundation(settings: SettingsStore(fileURL: nil)), services: services)
        shell.alerts.start()
        let following = Task { await desk.follow() }
        defer {
            following.cancel()
            shell.alerts.stop()
        }
        try await until { !shell.notch.state.peeks.isEmpty }
        let peek = try #require(shell.notch.state.peeks.first), action = try #require(peek.actions.first)
        #expect(drawer.questions.withLock { $0 } == 0)
        shell.notch.choose(action, on: peek)
        try await until { !desk.isClosed }
        #expect(drawer.questions.withLock { $0 } == 1)
        #expect(shell.notch.state.peeks.isEmpty)
    }

    private struct OtherVersion: SecretDrawer {
        let questions = MutexBox(0)
        func names() -> [String] { ["vault.1"] }
        func read(_ name: String, mayAsk: Bool) throws -> String? {
            guard mayAsk else { throw SecretsClosed() }
            questions.withLock { $0 += 1 }
            return "{}"
        }
        func write(_ text: String, to name: String) {}
        func remove(_ name: String) {}
    }

    private let services = AppServices.demo()

    private func shell(_ adjust: (inout AppSettings) -> Void = { _ in }) -> Shell {
        let settings = SettingsStore(fileURL: nil)
        adjust(&settings.settings)
        return Shell(ShellFoundation(settings: settings), services: services)
    }

    @Test func aCertificateQuestionLeadsToTheConnections() async throws {
        let shell = shell(), notch = shell.notch
        shell.alerts.start()
        defer { shell.alerts.stop() }
        let answer = Task {
            await shell.foundation.confirmCertificate(LocalCertificateRequest(
                connectionName: "Obsidian", address: "127.0.0.1:27124", fingerprint: "A1:B2", isChange: false
            ))
        }
        try await until { !notch.state.peeks.isEmpty }
        #expect(notch.state.peeks.first?.route == .connections)
        let question = try #require(shell.foundation.certificates.question)
        shell.foundation.certificates.answer(true, to: question.id)
        #expect(await answer.value)
        try await until { notch.state.peeks.isEmpty }
    }

    /// The page of the calendars celebrates by itself.
    @Test func anAccountOfTheAgendaIsAnnouncedWhereNobodySeesItArrive() async throws {
        let shell = shell { $0.general.didOnboard = true }, notch = shell.notch
        shell.alerts.start()
        defer { shell.alerts.stop() }
        let account = DemoData.calendars[1], desk = try #require(services.calendarDesk)
        notch.send(.open(.connections))
        desk.onArrival(account)
        notch.send(.close)
        #expect(notch.state.peeks.isEmpty)
        desk.onArrival(account)
        let peek = try #require(notch.state.peeks.first)
        #expect(peek.service == "outlook" && peek.message == account.name && peek.route == .connections)
    }

    @Test func aCertificateQuestionSurvivesThePanelClosing() async throws {
        let shell = shell { $0.general.didOnboard = true }, notch = shell.notch
        shell.alerts.start()
        defer { shell.alerts.stop() }
        notch.send(.open(.connections))
        let answer = Task {
            await shell.foundation.confirmCertificate(LocalCertificateRequest(
                connectionName: "Obsidian", address: "127.0.0.1:27124", fingerprint: "A1:B2", isChange: false
            ))
        }
        try await until { shell.foundation.certificates.question != nil }
        #expect(notch.state.peeks.isEmpty, "the panel shows the question itself")
        notch.send(.close)
        try await until { notch.state.notice?.route == .connections }
        notch.send(.open(.home))
        try await until { notch.state.peeks.isEmpty }
        shell.foundation.certificates.answer(false, to: try #require(shell.foundation.certificates.question).id)
        #expect(await answer.value == false)
    }

    @Test func theFirstRunDoesNotComeBackOnceItEnded() {
        #expect(Shell.firstScreen(didOnboard: false, returning: nil) == .onboarding)
        #expect(Shell.firstScreen(didOnboard: false, returning: .home) == .onboarding)
        #expect(Shell.firstScreen(didOnboard: true, returning: .onboarding) == nil)
        #expect(Shell.firstScreen(didOnboard: true, returning: .settings(.privacy)) == .settings(.privacy))
        #expect(Shell.firstScreen(didOnboard: true, returning: nil) == nil)
    }

    @Test func quittingWaitsForTheAnswerOfThePerson() throws {
        let shell = shell(), notch = shell.notch
        shell.alerts.start()
        defer { shell.alerts.stop() }
        var quits = 0
        shell.foundation.actions.onQuit = { quits += 1 }
        func answer(_ index: Int) throws {
            shell.context.askToQuit()
            let notice = try #require(notch.state.notice)
            #expect(notice.duration == nil)
            notch.choose(notice.actions[index], on: notice)
        }
        try answer(1)
        #expect(quits == 0)
        try answer(0)
        #expect(quits == 1)
        #expect(shell.mayQuit())
        #expect(notch.state.peeks.isEmpty)
    }

    /// Told, never told, and an app that is not told about.
    @Test(arguments: [(true, []), (false, []), (true, ["us.zoom.xos"])] as [(Bool, [String])])
    func aCallClosesThePanelWithOrWithoutTheOffer(_ detectsMeetings: Bool, _ muted: [String]) async throws {
        let settings = SettingsStore(fileURL: nil)
        settings.settings.general.didOnboard = true
        settings.settings.meetings.detectsMeetings = detectsMeetings
        settings.settings.meetings.mutedApps = muted
        var services = services
        services.meetingControl = DemoMeetingControl(live: nil, detected: DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom"))
        let shell = Shell(ShellFoundation(settings: settings), services: services), notch = shell.notch
        notch.send(.open(.home))
        shell.alerts.start()
        defer { shell.alerts.stop() }
        try await until { !notch.state.isExpanded }
        if detectsMeetings, muted.isEmpty {
            // The calendar is asked first.
            try await until { !notch.state.peeks.isEmpty }
        } else {
            #expect(notch.state.peeks.isEmpty)
        }
    }

    @Test func anAnswerAboutAMeetingGoesOnBesideTheNotch() async throws {
        let shell = shell(), notch = shell.notch, desk = MeetingsDesk(), meeting = DemoData.pastMeeting.id
        try await services.meetings.save(DemoData.pastMeeting)
        let (answer, words) = AsyncThrowingStream<String, any Error>.makeStream()
        shell.activities.desk = desk
        shell.alerts.desk = desk
        shell.activities.start()
        shell.alerts.start()
        defer {
            shell.activities.stop()
            shell.alerts.stop()
        }
        desk.ask(about: meeting, control: HeldControl(answer: answer)).ask("What is left?")
        try await until { notch.state.activities.contains(.answering(meeting: meeting)) }
        words.yield("The video.")
        words.finish()
        try await until { notch.state.peeks.contains { $0.message == "The video." } }
        try await until { !notch.state.activities.contains(.answering(meeting: meeting)) }
        let notice = try #require(notch.state.peeks.first { $0.message == "The video." })
        notch.choose(try #require(notice.actions.first), on: notice)
        #expect(notch.state.route == .meetings(meeting: meeting) && notch.state.isExpanded)
    }

    /// Answers when the test says.
    private struct HeldControl: MeetingControlling {
        let answer: AsyncThrowingStream<String, any Error>
        func live() -> AsyncStream<LiveMeeting?> { AsyncStream { $0.finish() } }
        func mentions() -> AsyncStream<MeetingMention> { AsyncStream { $0.finish() } }
        func detected() -> AsyncStream<DetectedMeeting?> { AsyncStream { $0.finish() } }
        func start(_ meeting: DetectedMeeting?, event: CalendarEvent?, project: UUID?) -> UUID { UUID() }
        func stop() {}
        func takeShot() {}
        func setSnapshots(_ isOn: Bool) {}
        func ask(_ question: String, about meetingID: UUID) -> AsyncThrowingStream<String, any Error> { answer }
        func summarize(meetingID: UUID) {}
    }

    /// The overlay of the choice covers the panel, which would open unseen and take the keyboard.
    @Test func openingAScreenByShortcutEndsTheChoiceOfAnArea() {
        let shell = shell { $0.general.didOnboard = true }, notch = shell.notch, captures = shell.context.captures
        let shortcuts: [(NotchRoute, () -> Void)] = [(.clipboard, shell.openClipboard), (.player, shell.openPlayer), (.home, shell.write)]
        for (route, press) in shortcuts {
            shell.foundation.actions.beginScreenshot()
            #expect(captures.phase == .preparing)
            press()
            #expect(captures.phase == .idle)
            #expect(notch.state.isExpanded)
            #expect(notch.state.route == route)
            notch.send(.close)
        }
    }

    @Test func anUnknownActionIsHarmless() {
        let shell = shell()
        shell.alerts.start()
        defer { shell.alerts.stop() }
        let action = Peek.Action(id: "x", title: "X"), peek = Peek(symbol: "x", title: "X", actions: [action])
        shell.notch.send(.show(peek))
        shell.notch.choose(action, on: peek)
        #expect(shell.notch.state.peeks.isEmpty)
    }
}

@MainActor @Suite struct FollowTests {
    @Observable final class Source {
        var numbers = [1, 1]
    }

    @Test func onlyChangesArrive() async throws {
        let source = Source()
        var seen: [Int] = []
        let task = follow({ source.numbers[0] }) { seen.append($0) }
        defer { task.cancel() }
        try await until { seen == [1] }
        // The other half of the same property, which `Observations` reports as a change of the first.
        for number in 2..<6 {
            source.numbers[1] = number
            try await Task.sleep(for: .milliseconds(5))
        }
        source.numbers[0] = 9
        try await until { seen.count > 1 }
        #expect(seen == [1, 9])
    }
}

@MainActor @Suite struct CaptureStageTests {
    /// Windows need the connection to the window server that this opens.
    init() { _ = NSApplication.shared }

    @Test func anEditorThatOpensAfterThePanicStaysHiddenUntilTheNextOpening() throws {
        let screen = try #require(NSScreen.screens.first, "needs a display")
        let stage = ShellCaptureStage(factory: StealthWindowFactory(hidesFromCapture: true)) { screen }
        let window = CaptureEditorWindow(
            id: UUID(), title: "t", size: CGSize(width: 400, height: 300), minSize: CGSize(width: 200, height: 200),
            content: AnyView(Color.clear)
        )
        func isVisible() -> Bool { NSApplication.shared.windows.contains { $0.title == "t" && $0.isVisible } }
        stage.setHidden(true)
        stage.openEditor(window)
        #expect(!isVisible())
        stage.setHidden(false)
        #expect(isVisible())
        stage.closeEditor(window.id)
        #expect(!isVisible())
    }
}

/// Lets the other tasks run until something is true.
@MainActor func until(_ condition: () -> Bool) async throws {
    for _ in 0..<5_000 where !condition() { try await Task.sleep(for: .milliseconds(2)) }
    #expect(condition())
}
