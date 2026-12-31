import Foundation
import Testing
@testable import NocthlyCore

@Suite struct PermissionPhaseTests {
    @Test func aQuestionOfMacOSGoesThroughAskingToTheAnswer() {
        #expect(PermissionPhase.idle.after(.asked) == .asking)
        #expect(PermissionPhase.asking.after(.answered(.granted)) == .granted)
        #expect(PermissionPhase.asking.after(.answered(.denied)) == .blocked(.denied))
        // Nobody answered: it can be asked again.
        #expect(PermissionPhase.asking.after(.answered(.notDetermined)) == .idle)
    }

    @Test func lookingDoesNotDisturbARequestInCourse() {
        #expect(PermissionPhase.asking.after(.read(.notDetermined)) == .asking)
        #expect(PermissionPhase.waiting.after(.read(.denied)) == .waiting)
        #expect(PermissionPhase.waiting.after(.read(.granted)) == .granted)
    }

    @Test func aNoIsRememberedWhereMacOSDoesNotTellIt() {
        #expect(PermissionPhase.waiting.after(.left) == .blocked(.denied))
        #expect(PermissionPhase.blocked(.denied).after(.read(.notDetermined)) == .blocked(.denied))
        #expect(PermissionPhase.blocked(.denied).after(.read(.granted)) == .granted)
    }

    @Test func aPermissionTakenBackIsNoticed() {
        #expect(PermissionPhase.granted.after(.read(.denied)) == .blocked(.denied))
        #expect(PermissionPhase.granted.after(.read(.notDetermined)) == .idle)
    }

    @Test func aGrantThatNeedsReopeningStaysSoUntilThen() {
        let phase = PermissionPhase.waiting.after(.reopeningNeeded)
        #expect(phase == .blocked(.needsReopening))
        #expect(phase.after(.read(.granted)) == phase)
    }
}

@MainActor @Suite struct PermissionCenterTests {
    private func center(_ mac: FakeMac) -> PermissionCenter { PermissionCenter(mac, heartbeat: .milliseconds(5)) }

    @Test func meetingsAskForTheirTwoPermissionsInTurn() async {
        let mac = FakeMac(answers: [.microphone: .granted, .systemAudio: .granted]), center = center(mac)
        #expect(await center.ask(.microphone, .systemAudio))
        #expect(mac.asked == [.microphone, .systemAudio])
        #expect(center.phase(of: .microphone).isGranted && center.phase(of: .systemAudio).isGranted)
        #expect(center.request == nil)
    }

    @Test func theFirstNoEndsTheSequence() async {
        let mac = FakeMac(answers: [.microphone: .denied]), center = center(mac)
        #expect(await !center.ask(.microphone, .systemAudio))
        #expect(mac.asked == [.microphone])
        #expect(center.phase(of: .microphone) == .blocked(.denied))
        #expect(mac.panes.isEmpty, "a no is not answered with System Settings")
    }

    @Test func aSwitchFlippedDuringTheFirstLookIsNoticed() async throws {
        let mac = FakeMac(statuses: [.microphone: .denied, .calendar: .granted]), center = center(mac)
        mac.onLook = { mac.turnOn(.microphone) }
        let watching = Task { await center.watch([.microphone, .calendar]) }
        try await until { center.phase(of: .microphone).isGranted }
        watching.cancel()
    }

    @Test func whatWasGrantedIsNotAskedAgain() async {
        let mac = FakeMac(statuses: [.microphone: .granted], answers: [.systemAudio: .granted]), center = center(mac)
        #expect(await center.ask(.microphone, .systemAudio))
        #expect(mac.asked == [.systemAudio])
    }

    @Test func afterANoTheSwitchIsInSystemSettings() async {
        let mac = FakeMac(statuses: [.microphone: .denied]), center = center(mac)
        mac.onOpen = { mac.turnOn(.microphone) }
        #expect(await center.ask(.microphone))
        #expect(mac.asked.isEmpty)
        #expect(mac.panes == [.microphone])
        #expect(center.phase(of: .microphone).isGranted)
    }

    @Test func theScreenIsAskedForFirstAndThenWaited() async throws {
        let mac = FakeMac(leadsToSettings: true), center = center(mac)
        let answer = Task { await center.ask(.screenRecording) }
        try await until { center.phase(of: .screenRecording) == .waiting }
        #expect(center.request?.current == .screenRecording)
        #expect(mac.panes.isEmpty, "the question of macOS already leads there")
        mac.turnOn(.screenRecording)
        #expect(await answer.value)
    }

    @Test func aNoToTheScreenDoesNotWait() async {
        let mac = FakeMac(answers: [.screenRecording: .denied]), center = center(mac)
        #expect(await !center.ask(.screenRecording))
        #expect(center.phase(of: .screenRecording) == .blocked(.denied))
        // The second time there is no question to show any more.
        mac.onOpen = { mac.turnOn(.screenRecording) }
        #expect(await center.ask(.screenRecording))
        #expect(mac.asked == [.screenRecording])
        #expect(mac.panes == [.screenRecording])
    }

    @Test func leavingSystemSettingsEndsTheWait() async throws {
        let mac = FakeMac(statuses: [.calendar: .denied]), center = center(mac)
        let answer = Task { await center.ask(.calendar) }
        try await until { center.phase(of: .calendar) == .waiting }
        mac.leaveSettings()
        #expect(await !answer.value)
        #expect(center.phase(of: .calendar) == .blocked(.denied))
    }

    @Test func aGrantThatThisCopyCannotUseSaysSo() async {
        let mac = FakeMac(statuses: [.microphone: .denied], needsReopening: true), center = center(mac)
        mac.onOpen = { mac.turnOn(.microphone) }
        #expect(await !center.ask(.microphone))
        #expect(center.phase(of: .microphone) == .blocked(.needsReopening))
    }

    @Test func askingAgainWhileItWaitsShowsSystemSettingsAgain() async throws {
        let mac = FakeMac(statuses: [.calendar: .denied]), center = center(mac)
        let first = Task { await center.ask(.calendar) }
        try await until { center.phase(of: .calendar) == .waiting }
        let second = Task { await center.ask(.calendar) }
        try await until { mac.panes == [.calendar, .calendar] }
        mac.turnOn(.calendar)
        #expect(await first.value)
        #expect(await second.value)
    }

    @Test func aFeatureStandsWhereItsFirstMissingPermissionDoes() async {
        let mac = FakeMac(statuses: [.microphone: .granted, .systemAudio: .denied]), center = center(mac)
        #expect(!center.isKnown(.microphone))
        await center.refresh()
        #expect(center.isKnown(.microphone))
        #expect(center.phase(of: [.microphone]) == .granted)
        #expect(center.phase(of: [.microphone, .systemAudio]) == .blocked(.denied))
        #expect(center.phase(of: [.microphone, .calendar, .systemAudio]) == .idle)
    }

    @Test func systemSettingsLeavesOnceTheSwitchIsOn() async throws {
        let mac = FakeMac(statuses: [.calendar: .denied]), center = center(mac)
        mac.onOpen = { mac.turnOn(.calendar) }
        #expect(await center.ask(.calendar))
        try await until { mac.wasPutAway }
    }

    @Test func anotherRequestTakesTheTurnOfOneThatWaits() async throws {
        let mac = FakeMac(statuses: [.calendar: .denied], answers: [.microphone: .granted]), center = center(mac)
        let first = Task { await center.ask(.calendar) }
        try await until { center.phase(of: .calendar) == .waiting }
        #expect(await center.ask(.microphone))
        #expect(await !first.value)
        #expect(center.phase(of: .calendar) == .blocked(.denied))
    }

    @Test func thePersonCanStopWaiting() async throws {
        let mac = FakeMac(statuses: [.reminders: .denied]), center = center(mac)
        let answer = Task { await center.ask(.reminders) }
        try await until { center.phase(of: .reminders) == .waiting }
        center.stopWaiting()
        #expect(await !answer.value)
    }

    @Test func stoppingWhileMacOSAsksDoesNotGoOnToTheSettings() async throws {
        let mac = FakeMac(leadsToSettings: true), center = center(mac)
        mac.onRequest = { await center.stopWaiting() }
        #expect(await !center.ask(.screenRecording))
        #expect(center.phase(of: .screenRecording) == .blocked(.denied))
        #expect(center.request == nil)
    }

    @Test func askingTheServiceDirectlyIsTheSameRequest() async {
        let mac = FakeMac(answers: [.calendar: .granted]), center = center(mac)
        let service = GuidedPermissions(center: center)
        #expect(await service.request(.calendar) == .granted)
        #expect(center.phase(of: .calendar).isGranted)
        // Handing it back does not wrap it twice.
        #expect(PermissionCenter(service).service is FakeMac)
    }

    @Test func aScreenFollowsWhatChangesElsewhere() async throws {
        let mac = FakeMac(statuses: [.microphone: .granted]), center = center(mac)
        let watching = Task { await center.watch([.microphone]) }
        defer { watching.cancel() }
        try await until { center.phase(of: .microphone).isGranted }
        mac.turnOff(.microphone)
        try await until { center.phase(of: .microphone) == .blocked(.denied) }
    }

    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<5_000 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("it never happened")
    }
}

@Suite struct ScreenAccessTests {
    private func window(_ title: String, owner: Int32 = 2, layer: Int = 0, alpha: Double = 1) -> ScreenWindow {
        ScreenWindow(id: 1, owner: owner, layer: layer, alpha: alpha, frame: .zero, title: title)
    }

    @Test func readableTitlesOfOtherAppsMeanYes() {
        #expect(ScreenAccess.verdict([window(""), window("Inbox")], own: 1) == true)
        #expect(ScreenAccess.verdict([window(""), window("")], own: 1) == false)
    }

    @Test func itsOwnWindowsAndTheOnesOfTheSystemSayNothing() {
        #expect(ScreenAccess.verdict([window("Mine", owner: 1)], own: 1) == nil)
        #expect(ScreenAccess.verdict([window("Menu bar", layer: 25), window("", owner: 3)], own: 1) == false)
        #expect(ScreenAccess.verdict([window("Ghost", alpha: 0)], own: 1) == nil)
        #expect(ScreenAccess.verdict([], own: 1) == nil)
    }
}

/// A Mac whose person answers what the test says.
private final class FakeMac: PermissionsService {
    private struct State {
        var statuses: [PermissionKind: PermissionStatus]
        var asked: [PermissionKind] = [], panes: [PermissionKind] = []
        var isInSettings = false, wasPutAway = false
        var onOpen: (@Sendable () -> Void)?
        var onRequest: (@Sendable () async -> Void)?
        var onLook: (@Sendable () -> Void)?
    }

    private let state: MutexBox<State>
    private let answers: [PermissionKind: PermissionStatus]
    private let leadsToSettings: Bool
    private let isTooEarly: Bool
    private let changed = ChangeBroadcaster<Void>()

    init(
        statuses: [PermissionKind: PermissionStatus] = [:], answers: [PermissionKind: PermissionStatus] = [:],
        leadsToSettings: Bool = false, needsReopening: Bool = false
    ) {
        state = MutexBox(State(statuses: statuses))
        self.answers = answers
        self.leadsToSettings = leadsToSettings
        isTooEarly = needsReopening
    }

    var asked: [PermissionKind] { state.withLock(\.asked) }
    var panes: [PermissionKind] { state.withLock(\.panes) }
    var wasPutAway: Bool { state.withLock(\.wasPutAway) }
    var onOpen: (@Sendable () -> Void)? {
        get { state.withLock(\.onOpen) }
        set { state.withLock { $0.onOpen = newValue } }
    }

    var onRequest: (@Sendable () async -> Void)? {
        get { state.withLock(\.onRequest) }
        set { state.withLock { $0.onRequest = newValue } }
    }

    /// Once, before the answer about the calendar.
    var onLook: (@Sendable () -> Void)? {
        get { state.withLock(\.onLook) }
        set { state.withLock { $0.onLook = newValue } }
    }

    func turnOn(_ kind: PermissionKind) { set(.granted, for: kind) }
    func turnOff(_ kind: PermissionKind) { set(.denied, for: kind) }
    func leaveSettings() { state.withLock { $0.isInSettings = false } }

    func closeSettings() async {
        state.withLock {
            $0.isInSettings = false
            $0.wasPutAway = true
        }
    }

    private func set(_ status: PermissionStatus, for kind: PermissionKind) {
        state.withLock { $0.statuses[kind] = status }
        changed.send(())
    }

    func status(of kind: PermissionKind) async -> PermissionStatus {
        if kind == .calendar, let look = onLook {
            onLook = nil
            look()
        }
        return state.withLock { $0.statuses[kind] ?? .notDetermined }
    }

    func request(_ kind: PermissionKind) async -> PermissionStatus {
        await onRequest?()
        return state.withLock {
            $0.asked.append(kind)
            if leadsToSettings { $0.isInSettings = true }
            // macOS answers "not yet" for the screen, whatever the person said.
            if let answer = answers[kind], !kind.isSwitchedInSettings { $0.statuses[kind] = answer }
            return answers[kind] ?? .notDetermined
        }
    }

    func openSettings(for kind: PermissionKind) async {
        state.withLock {
            $0.panes.append(kind)
            $0.isInSettings = true
        }
        onOpen?()
    }

    func changes() -> AsyncStream<Void> { changed.stream() }
    func isInSettings() async -> Bool { state.withLock(\.isInSettings) }
    func needsReopening(for kind: PermissionKind) async -> Bool { isTooEarly }
}
