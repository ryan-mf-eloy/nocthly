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
        #expect(store.saveProblem != nil)
        #expect(store.reader().general.userName == "Ana")
        try FileManager.default.removeItem(at: blocker)
        store.settings.general.userName = "Bia"
        #expect(store.saveProblem == nil)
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
    @Test func aNoticeShownAgainGetsItsWholeTime() async {
        let notch = NotchModel(), id = UUID()
        notch.send(.show(Peek(id: id, symbol: "video", title: "1", duration: 0.05)))
        notch.send(.show(Peek(id: id, symbol: "video", title: "2", duration: 60)))
        try? await Task.sleep(for: .milliseconds(150))
        #expect(notch.state.peeks.map(\.title) == ["2"])
        notch.send(.show(Peek(id: id, symbol: "video", title: "3", duration: 0.01)))
        for _ in 0..<500 where !notch.state.peeks.isEmpty { try? await Task.sleep(for: .milliseconds(2)) }
        #expect(notch.state.peeks.isEmpty)
    }
}
