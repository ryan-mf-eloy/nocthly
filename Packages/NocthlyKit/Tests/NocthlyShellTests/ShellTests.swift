import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyMCP
import Testing
@testable import NocthlyShell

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
        let foundation = ShellFoundation(settings: SettingsStore(fileURL: nil)), services = AppServices.demo()
        let shell = Shell(foundation, services: services), notch = shell.notch
        shell.activities.start()
        defer { shell.activities.stop() }
        try await until { !notch.state.activities.isEmpty }
        await services.meetingControl.stop()
        try await until { notch.state.activities.isEmpty }
    }
}

@MainActor @Suite struct NoticeTests {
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

/// Lets the other tasks run until something is true.
@MainActor private func until(_ condition: () -> Bool) async throws {
    for _ in 0..<2000 where !condition() { try await Task.sleep(for: .milliseconds(2)) }
    #expect(condition())
}
