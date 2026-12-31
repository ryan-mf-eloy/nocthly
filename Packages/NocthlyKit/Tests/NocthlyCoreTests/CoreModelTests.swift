import Foundation
import Testing
@testable import NocthlyCore

@Suite("Notch state")
struct NotchStateTests {
    @Test func toggleRemembersTheRoute() {
        var state = NotchState()
        #expect(state.phase == .disguised)
        state.handle(.open(.notes(note: nil)))
        state.handle(.toggle)
        #expect(state.phase == .disguised)
        state.handle(.toggle)
        #expect(state.phase == .expanded(.notes(note: nil)))
    }

    @Test func escapeGoesBackBeforeClosing() {
        var state = NotchState()
        state.handle(.open(.notes(note: UUID())))
        state.handle(.escape)
        #expect(state.phase == .expanded(.notes(note: nil)))
        state.handle(.escape)
        #expect(state.phase == .disguised)
    }

    @Test func onboardingIgnoresEscapeAndOutsideClicks() {
        var state = NotchState()
        state.handle(.open(.onboarding))
        state.handle(.escape)
        state.handle(.outsideClick)
        #expect(state.phase == .expanded(.onboarding))
    }

    @Test func pinnedPanelSurvivesOutsideClicks() {
        var state = NotchState()
        state.handle(.open(.home))
        state.isPinned = true
        state.handle(.outsideClick)
        #expect(state.phase == .expanded(.home))
        state.handle(.close)
        #expect(!state.isPinned)
    }

    @Test func peeksQueueAndActivitiesShowByPriority() {
        var state = NotchState()
        let meeting = LiveActivity.meeting(id: UUID(), startedAt: .now)
        let recording = LiveActivity.recording(startedAt: .now)
        state.handle(.activities([meeting, recording]))
        #expect(state.phase == .compact(recording))
        let first = Peek(symbol: "bell", title: "1"), second = Peek(symbol: "bell", title: "2")
        state.handle(.show(first))
        state.handle(.show(second))
        #expect(state.phase == .peek(first))
        state.handle(.dismissPeek(id: first.id))
        #expect(state.phase == .peek(second))
    }

    @Test func panicHidesEverythingUntilReopened() {
        var state = NotchState()
        state.handle(.activities([.recording(startedAt: .now)]))
        state.handle(.open(.home))
        state.handle(.panic)
        #expect(state.phase == .disguised)
        state.handle(.show(Peek(symbol: "bell", title: "later")))
        #expect(state.phase == .disguised)
        state.handle(.toggle)
        #expect(state.phase == .expanded(.home))
        // A passing notice from the hidden time is old news by now.
        #expect(state.notice == nil)
    }

    @Test func aPassingNoticeGoesBeforeOneThatWaitsForAnAnswer() {
        var state = NotchState()
        let approval = Peek(symbol: "hand.raised", title: "Allow?", duration: nil)
        let call = Peek(symbol: "person", title: "You were called", duration: 25)
        state.handle(.show(approval))
        state.handle(.show(call))
        #expect(state.phase == .peek(call))
        state.handle(.dismissPeek(id: call.id))
        #expect(state.phase == .peek(approval))
    }

    @Test func noticesAlsoShowInTheOpenPanelButNotInTheFirstRun() {
        var state = NotchState()
        let notice = Peek(symbol: "bell", title: "1")
        state.handle(.show(notice))
        state.handle(.open(.onboarding))
        #expect(state.notice == nil)
        state.handle(.open(.notes(note: nil)))
        #expect(state.notice == notice)
        #expect(state.phase == .expanded(.notes(note: nil)))
    }

    @Test func aLongNoticeGetsRoomForItsText() {
        func height(_ message: String) -> CGFloat {
            NotchLayout.size(for: .peek(Peek(symbol: "x", title: "x", message: message)), notch: CGSize(width: 190, height: 32)).height
        }
        #expect(height("One line.") == height(String(repeating: "word ", count: 14)))
        #expect(height(String(repeating: "word ", count: 40)) > height("One line."))
        #expect(height(String(repeating: "word ", count: 4000)) < 260)
    }
}

/// How long notices stay, with real but short times.
@MainActor @Suite("Notice time", .timeLimit(.minutes(1)))
struct NoticeTimeTests {
    private let notch = NotchModel()

    private func notice(_ title: String, _ duration: TimeInterval?, id: UUID = UUID()) -> Peek {
        Peek(id: id, symbol: "bell", title: title, duration: duration)
    }

    private func until(_ condition: () -> Bool) async throws {
        while !condition() { try await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func theSecondInLineGetsItsFullTime() async throws {
        let second = notice("2", 0.5)
        notch.send(.show(notice("1", 0.5)))
        notch.send(.show(second))
        try await until { notch.state.peeks.count == 1 }
        let start = ContinuousClock.now
        #expect(notch.state.phase == .peek(second))
        try await until { notch.state.peeks.isEmpty }
        #expect(ContinuousClock.now - start > .seconds(0.4))
    }

    @Test func aNoticeShownAgainStartsOver() async throws {
        let id = UUID()
        notch.send(.show(notice("old call", 0.3, id: id)))
        try await Task.sleep(for: .seconds(0.1))
        notch.send(.show(notice("new call", nil, id: id)))
        try await Task.sleep(for: .seconds(0.5))
        #expect(notch.state.peeks.map(\.title) == ["new call"])
    }

    @Test func aNoticeUnderThePointerStaysAndKeepsItsPlace() async throws {
        let approval = notice("Allow?", nil), call = notice("You were called", 0.2)
        notch.send(.show(approval))
        notch.holdNotice(true)
        notch.send(.show(call))
        #expect(notch.state.phase == .peek(approval))
        notch.holdNotice(false)
        #expect(notch.state.phase == .peek(call))
        notch.holdNotice(true)
        try await Task.sleep(for: .seconds(0.5))
        #expect(notch.state.phase == .peek(call))
        notch.holdNotice(false)
        try await until { notch.state.phase == .peek(approval) }
    }

    @Test func aNoticeDoesNotRunOutBehindTheFirstRun() async throws {
        notch.send(.open(.onboarding))
        notch.send(.show(notice("x", 0.1)))
        try await Task.sleep(for: .seconds(0.4))
        #expect(notch.state.peeks.count == 1)
        notch.send(.close)
        try await until { notch.state.peeks.isEmpty }
    }
}

@Suite("Settings")
struct SettingsTests {
    @Test func missingAndBrokenKeysTakeDefaults() throws {
        let json = #"{"general":{"userName":"Ana","launchAtLogin":"oops"},"future":1}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.general.userName == "Ana")
        #expect(settings.general.launchAtLogin == false)
        #expect(settings.privacy.hidesFromCapture)
        #expect(settings.capture.framesPerSecond == 60)
    }

    @Test func roundTrip() throws {
        var settings = AppSettings()
        settings.general.language = .english
        settings.ai.models[.summary] = ModelRef(backend: .geminiAPI, model: "x")
        settings.notes.mirrorFolder = URL(fileURLWithPath: "/tmp/vault")
        let data = try JSONEncoder().encode(settings)
        #expect(String(decoding: data, as: UTF8.self).contains(#""summary":{"#))
        #expect(try JSONDecoder().decode(AppSettings.self, from: data) == settings)
    }

    @Test func purposesFallBackToTheAssistantModel() {
        var settings = AppSettings()
        #expect(settings.model(for: .quick) == nil)
        settings.ai.models[.assistant] = ModelRef(backend: .claudeCLI, model: "")
        #expect(settings.model(for: .quick)?.backend == .claudeCLI)
    }

    @MainActor @Test func storePersists() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "nocthly-\(UUID())/settings.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = SettingsStore(fileURL: url)
        store.settings.appearance.background = .gradient
        #expect(store.reader().appearance.background == .gradient)
        #expect(SettingsStore(fileURL: url).settings.appearance.background == .gradient)
    }
}

@Suite("Values")
struct ValueTests {
    @Test func jsonKeepsNumbersAndNesting() throws {
        let value = try JSONValue(parsing: #"{"a":[1,2.5,true,null,"x"]}"#)
        #expect(value["a"]?[0] == .int(1))
        #expect(value["a"]?[1] == .double(2.5))
        #expect(value["a"]?[2] == .bool(true))
        #expect(value["a"]?[3] == .null)
        #expect(value.jsonString == #"{"a":[1,2.5,true,null,"x"]}"#)
    }

    @Test(arguments: [
        ("# Plano\ntexto", "Plano"), ("\n\n- [ ] Comprar pão", "Comprar pão"), ("**x**", "**x**"), ("#### ", nil),
    ] as [(String, String?)])
    func noteTitle(body: String, expected: String?) {
        let title = Note(body: body).title
        if let expected { #expect(title == expected) } else { #expect(["Nota sem título", "Untitled note"].contains(title)) }
    }

    @Test func languageFollowsTheSystem() {
        #expect(AppLanguage.preferred(from: ["pt-PT", "en"]) == .portuguese)
        #expect(AppLanguage.preferred(from: ["fr-FR"]) == .english)
        #expect(AppLanguage.preferred(from: []) == .english)
    }

    @Test func broadcasterReachesEveryListener() async {
        let broadcaster = ChangeBroadcaster<Int>()
        var first = broadcaster.stream().makeAsyncIterator()
        var second = broadcaster.stream().makeAsyncIterator()
        broadcaster.send(7)
        #expect(await first.next() == 7)
        #expect(await second.next() == 7)
    }
}
