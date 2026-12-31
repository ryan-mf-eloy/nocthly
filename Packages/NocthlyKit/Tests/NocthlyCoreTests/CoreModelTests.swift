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
        state.closesOnOutsideClick = true
        state.handle(.open(.home))
        state.isPinned = true
        state.handle(.outsideClick)
        #expect(state.phase == .expanded(.home))
        state.handle(.close)
        #expect(!state.isPinned)
    }

    @Test func theAppInFrontKeepsTheKeyboardAndThePanelStays() {
        var state = NotchState()
        state.handle(.toggle)
        #expect(state.keyboard == .away)
        state.handle(.outsideClick)
        #expect(state.phase == .expanded(.home))
        state.closesOnOutsideClick = true
        state.handle(.outsideClick)
        #expect(state.phase == .disguised)
    }

    @Test func aFieldBorrowsTheKeyboardAndEscapeOnlyGivesItBack() {
        var state = NotchState()
        state.handle(.borrowKeyboard)
        #expect(state.keyboard == .away, "nothing is open")
        state.handle(.open(.notes(note: UUID())))
        state.handle(.borrowKeyboard)
        #expect(state.keyboard == .lent)
        let phase = state.phase
        state.handle(.escape)
        #expect(state.keyboard == .away)
        #expect(state.phase == phase)
    }

    @Test func whatOpenedToBeWrittenInClosesWithEscape() {
        var state = NotchState()
        state.handle(.write(.notes(note: UUID())))
        #expect(state.keyboard == .opened)
        state.handle(.escape)
        #expect(state.phase == .disguised)
        #expect(state.keyboard == .away)

        state.handle(.open(.home))
        state.handle(.write(.home))
        #expect(state.keyboard == .lent, "it was open already, so it stays")
    }

    @Test func theKeyboardGoesBackByItself() {
        var state = NotchState()
        for event in [NotchState.Event.open(.captures(capture: nil)), .outsideClick, .returnKeyboard, .close, .panic] {
            state.handle(.open(.home))
            state.handle(.borrowKeyboard)
            #expect(state.keyboard == .lent)
            state.handle(event)
            #expect(state.keyboard == .away, "\(event)")
        }
        // Inside the same screen the person is still writing.
        state.handle(.write(.notes(note: nil)))
        state.handle(.open(.notes(note: UUID())))
        #expect(state.keyboard != .away)
    }

    @Test func thoseWhoLiveByTheKeyboardAlwaysHaveIt() {
        var state = NotchState()
        state.opensWithKeyboard = true
        state.handle(.toggle)
        state.handle(.open(.notes(note: UUID())))
        #expect(state.keyboard == .opened)
        state.handle(.escape)
        #expect(state.phase == .expanded(.notes(note: nil)))
        state.handle(.escape)
        #expect(state.phase == .disguised)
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

    @Test func aQuestionOfMacOSHasTheNotchForItself() {
        var state = NotchState()
        state.handle(.open(.settings(.privacy)))
        state.handle(.permission(.microphone))
        // An open panel is not closed by it: whoever asks decides.
        #expect(state.phase == .expanded(.settings(.privacy)))
        state.handle(.close)
        state.handle(.activities([.recording(startedAt: .now)]))
        state.handle(.show(Peek(symbol: "bell", title: "later")))
        #expect(state.phase == .compact(.permission(.microphone)))
        #expect(state.notice == nil)
        state.handle(.permission(nil))
        #expect(state.notice?.title == "later")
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

    @Test func theGreetingGivesWayToEverything() {
        var state = NotchState()
        state.handle(.greet(true))
        #expect(state.phase == .compact(.greeting))
        let recording = LiveActivity.recording(startedAt: .now)
        state.handle(.activities([recording]))
        #expect(state.phase == .compact(recording))
        state.handle(.activities([]))
        state.handle(.open(.home))
        state.handle(.close)
        #expect(state.phase == .disguised)
        state.handle(.greet(true))
        state.handle(.panic)
        #expect(state.phase == .disguised)
        state.handle(.greet(true))
        #expect(state.phase == .disguised)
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
        #expect(height("One line.") > height(""))
        #expect(height(String(repeating: "word ", count: 16)) > height("One line."))
        #expect(height(String(repeating: "word ", count: 4000)) < 200, "there is a limit")
    }

    @Test func aNoticeWithAPictureGetsRoomForIt() {
        let notch = CGSize(width: 190, height: 32)
        let picture = Peek.Picture(url: URL(filePath: "/tmp/a.png"), ratio: 1.6)
        let size = NotchLayout.size(for: .peek(Peek(symbol: "x", picture: picture, title: "x")), notch: notch)
        #expect(size.height >= notch.height + NotchLayout.noticePicture)
        #expect(size.width >= 380)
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
        let second = notice("2", 0.5), start = ContinuousClock.now
        notch.send(.show(notice("1", 0.5)))
        notch.send(.show(second))
        try await until { notch.state.peeks.count == 1 }
        #expect(notch.state.phase == .peek(second))
        try await until { notch.state.peeks.isEmpty }
        // Both times, one after the other. Counted from the start, so that a busy machine only makes it longer.
        #expect(ContinuousClock.now - start > .seconds(0.9))
    }

    @Test func theGreetingLeavesByItself() async throws {
        let notch = NotchModel()
        notch.greet(for: .milliseconds(20))
        #expect(notch.state.phase == .compact(.greeting))
        let end = ContinuousClock.now + .seconds(40)
        while notch.state.isGreeting, .now < end { try await Task.sleep(for: .milliseconds(5)) }
        #expect(notch.state.phase == .disguised)
    }

    @Test func aNoticeShownAgainStartsOver() async throws {
        let id = UUID()
        notch.send(.show(notice("old call", 0.3, id: id)))
        try await Task.sleep(for: .seconds(0.1))
        notch.send(.show(notice("new call", nil, id: id)))
        try await Task.sleep(for: .seconds(0.5))
        #expect(notch.state.peeks.map(\.title) == ["new call"])
    }

    @Test func theSameNoticeTwiceStillLeavesByItself() async throws {
        let mention = notice("You were called", 0.1)
        notch.send(.show(mention))
        notch.send(.show(mention))
        try await until { notch.state.peeks.isEmpty }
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

@Suite("Reasoning effort")
struct ReasoningEffortTests {
    private func model(_ efforts: [ReasoningEffort], _ standard: ReasoningEffort? = nil) -> ModelInfo {
        ModelInfo(ref: ModelRef(backend: .openAIAPI, model: "m"), name: "M", efforts: efforts, defaultEffort: standard)
    }

    @Test func aLevelTheModelLacksBecomesTheNearestBelow() {
        let four = model([.low, .medium, .high, .max], .medium)
        #expect(four.effort(closestTo: .medium) == .medium)
        #expect(four.effort(closestTo: .xhigh) == .high)
        #expect(four.effort(closestTo: .off) == .low)
        #expect(model([.medium, .high]).effort(closestTo: .max) == .high)
        #expect(four.effort(closestTo: ReasoningEffort(rawValue: "ultra")) == .medium)
        #expect(model([]).effort(closestTo: .high) == nil)
    }

    @Test func aDefaultTheModelLacksIsNoDefault() {
        #expect(model([.low, .high], .high).defaultEffort == .high)
        #expect(model([.low, .high], .medium).defaultEffort == nil)
        #expect(model([], .medium).defaultEffort == nil)
    }

    @Test func everyKnownLevelHasItsOwnName() {
        #expect(Set(ReasoningEffort.known.map(\.title)).count == ReasoningEffort.known.count)
        #expect(ReasoningEffort.xhigh.title == L("Muito alto", "Very high"))
        #expect(ReasoningEffort.off.title == L("Sem raciocínio", "None"))
        #expect(ReasoningEffort(rawValue: "ultra").title == "Ultra")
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

    @Test func levelsOfModelsSurviveEvenWhenUnknown() throws {
        var settings = AppSettings()
        #expect(settings.ai.efforts.isEmpty)
        let opus = ModelRef(backend: .anthropicAPI, model: "claude-opus-5-6"), codex = ModelRef(backend: .codexCLI, model: "")
        settings.ai.efforts = [opus: .xhigh, codex: ReasoningEffort(rawValue: "from-the-future")]
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
        #expect(decoded.ai.efforts[codex]?.rawValue == "from-the-future")
        // Files from before the setting, or damaged ones, lose nothing else.
        for json in [#"{"ai":{"instructions":"Hi"}}"#, #"{"ai":{"instructions":"Hi","efforts":[{"backend":"gone","model":""},"high"]}}"#] {
            let old = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
            #expect(old.ai.efforts.isEmpty)
            #expect(old.ai.instructions == "Hi")
        }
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

    @MainActor @Test func aFileThatCannotBeReadIsKept() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "nocthly-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "settings.json"), broken = #"{"general":{"userName":"Ana",}"#
        try Data(broken.utf8).write(to: url)
        let store = SettingsStore(fileURL: url)
        store.settings.general.userName = "Bia"
        #expect(try String(contentsOf: folder.appending(path: "settings.damaged.json"), encoding: .utf8) == broken)
        #expect(SettingsStore(fileURL: url).settings.general.userName == "Bia")
    }

    @MainActor @Test func aChangeThatCannotBeSavedSaysSo() throws {
        let blocker = FileManager.default.temporaryDirectory.appending(path: "nocthly-\(UUID())")
        try Data().write(to: blocker)
        defer { try? FileManager.default.removeItem(at: blocker) }
        let store = SettingsStore(fileURL: blocker.appending(path: "settings.json"))
        store.settings.general.userName = "Ana"
        #expect(store.isUnsaved)
        #expect(store.reader().general.userName == "Ana")
        try FileManager.default.removeItem(at: blocker)
        store.settings.general.userName = "Bia"
        #expect(!store.isUnsaved)
    }
}

@Suite("Values")
struct ValueTests {
    /// Conversations saved before the field existed have to open.
    @Test func toolResultsOpenWithAndWithoutAnInterruption() throws {
        let old = try JSONDecoder().decode(ToolResult.self, from: Data(#"{"callID":"1","content":[],"isError":true}"#.utf8))
        #expect(old == ToolResult(callID: "1", content: [], isError: true))
        let new = ToolResult.interrupted(.notAllowed, "No", callID: "1")
        #expect(new.isError)
        #expect(try JSONDecoder().decode(ToolResult.self, from: JSONEncoder().encode(new)) == new)
    }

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

    @Test func anotherLanguageIsOnlySpokenWhereItIsAskedFor() async {
        let usual = AppLanguage.current
        for language in AppLanguage.allCases {
            let elsewhere = AppLanguage.speaking(language) {
                // A store of settings made meanwhile says the same.
                AppLanguage.current = language
                #expect(L("Notas", "Notes") == (language == .portuguese ? "Notas" : "Notes"))
                return Task.detached { AppLanguage.current }
            }
            #expect(await elsewhere.value == usual)
            #expect(AppLanguage.current == usual)
        }
    }

    @Test func languageFollowsTheSystem() {
        #expect(AppLanguage.preferred(from: ["pt-PT", "en"]) == .portuguese)
        #expect(AppLanguage.preferred(from: ["fr-FR"]) == .english)
        #expect(AppLanguage.preferred(from: []) == .english)
    }

    @Test(arguments: [(40, "40 s"), (3_000, "50 min"), (4 * 3_600, "4 h"), (.infinity, nil), (.nan, nil), (1e300, nil), (0, nil)] as [(TimeInterval, String?)])
    func waitsAreInUnitsPeopleUse(wait: TimeInterval, expected: String?) throws {
        let text = try #require(AgentError.rateLimited(retryAfter: wait).errorDescription)
        let hasNumber = text.contains { $0.isNumber }
        if let expected { #expect(text.contains(" \(expected).")) } else { #expect(!hasNumber) }
    }

    @Test func aConflictCopyKeepsTheTextAndSaysWhatItIs() {
        let mark = L("(conflito)", "(conflict)")
        #expect(Note.conflictCopy(of: "\n# Plano\num", updatedAt: .now).body == "\n# Plano \(mark)\num")
        #expect(Note.conflictCopy(of: "```\nx\n```", updatedAt: .now).body == "\(mark)\n\n```\nx\n```")
        #expect(Note.conflictCopy(of: "", updatedAt: .now).body == mark)
    }

    /// 2 is announced by another thread while 1 is still being read.
    @Test(arguments: [true, false]) func aNewerValueIsNeverHiddenByAnOlderOne(isJoining: Bool) async {
        let broadcaster = ChangeBroadcaster<Int>(), (announced, continuation) = AsyncStream.makeStream(of: Void.self)
        let older = { () -> Int in
            Thread.detachNewThread {
                broadcaster.send(2)
                continuation.finish()
            }
            Thread.sleep(forTimeInterval: 0.05)
            return 1
        }
        let stream: AsyncStream<Int>
        if isJoining {
            stream = broadcaster.stream(startingWith: older())
        } else {
            stream = broadcaster.stream()
            broadcaster.send(older())
        }
        for await _ in announced {}
        var values = stream.makeAsyncIterator()
        #expect(await values.next() == 2)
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

@Suite("Notices")
@MainActor
struct NoticeTests {
    @Test func theWayBackBelongsToTheScreenThatSetIt() {
        let notch = NotchModel(), list = UUID(), detail = UUID()
        var steps = 0
        notch.setBack(id: detail, title: "Conexões") { steps += 1 }
        #expect(notch.goBack())
        #expect(steps == 1)
        // The list came in before the detail was gone.
        notch.setBack(id: list, title: nil, action: nil)
        notch.clearBack(id: detail)
        #expect(!notch.goBack())
        notch.setBack(id: list, title: "x") {}
        notch.clearBack(id: detail)
        #expect(notch.back?.title == "x")
    }

    @Test func theKeyboardIsToldApartFromTheScreen() {
        let notch = NotchModel()
        var (screens, keyboards) = (0, 0)
        notch.onChange = { _ in screens += 1 }
        notch.onKeyboard = { keyboards += 1 }
        notch.send(.open(.home))
        notch.send(.borrowKeyboard)
        notch.returnKeyboard()
        notch.returnKeyboard()
        #expect((screens, keyboards) == (1, 2))
        notch.write(in: .notes(note: nil))
        #expect((screens, keyboards) == (2, 2))
        #expect(notch.hasKeyboard)
        #expect(notch.writingTurn == 1)
    }

    @Test func aNoticeShownAgainGetsItsWholeTime() async {
        let notch = NotchModel(), id = UUID()
        notch.send(.show(Peek(id: id, symbol: "video", title: "1", duration: 0.05)))
        notch.send(.show(Peek(id: id, symbol: "video", title: "2", duration: 60)))
        try? await Task.sleep(for: .milliseconds(150))
        #expect(notch.state.peeks.map(\.title) == ["2"])
        notch.send(.show(Peek(id: id, symbol: "video", title: "3", duration: 0.01)))
        for _ in 0..<5_000 where !notch.state.peeks.isEmpty { try? await Task.sleep(for: .milliseconds(2)) }
        #expect(notch.state.peeks.isEmpty)
    }
}

@MainActor
struct PanelHeightTests {
    @Test func aScreenAsksForAHeightAndKeepsItUntilItIsLeft() {
        let notch = NotchModel()
        var calls = 0
        notch.onFit = { calls += 1 }
        notch.fitPanel(height: 300)
        #expect(notch.panelHeight == nil, "nothing is open")
        notch.send(.open(.home))
        notch.fitPanel(height: 384.2)
        #expect(notch.panelHeight == 385)
        notch.fitPanel(height: 385)
        #expect(calls == 1)
        notch.fitPanel(height: 5_000)
        #expect(notch.panelHeight == NotchLayout.panelHeights.upperBound)
        notch.send(.open(.settings(.general)))
        #expect(notch.panelHeight == nil)
    }

    @Test func aDetailOfTheSameScreenDoesNotChangeTheHeight() {
        let notch = NotchModel()
        notch.send(.open(.notes(note: nil)))
        notch.fitPanel(height: 520)
        notch.send(.open(.notes(note: UUID())))
        #expect(notch.panelHeight == 520)
        notch.fitPanel(height: nil)
        #expect(notch.panelHeight == nil)
    }

    @Test func everyScreenHasTheSameWidth() {
        for tab in NotchRoute.Tab.allCases {
            #expect(NotchLayout.size(for: NotchRoute(tab: tab)).width == NotchLayout.panelWidth)
        }
    }
}
