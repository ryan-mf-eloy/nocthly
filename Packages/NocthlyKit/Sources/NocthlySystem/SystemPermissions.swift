import AppKit
import AVFAudio
import CoreGraphics
import EventKit
import Foundation
import NocthlyCore
import ScreenCaptureKit

/// Reads and asks for permissions. Every answer is the one of now: macOS keeps old ones for as long as the app runs.
public struct SystemPermissions: PermissionsService {
    private let systemAudio: any SystemAudioAccess
    /// When the app opened System Settings. One that the person opened is not the app's to close.
    private let openedSettings = MutexBox<Date?>(nil)

    /// - Parameter systemAudio: whoever records the sound of other apps, the only way to ask for it and to check it.
    public init(systemAudio: any SystemAudioAccess) { self.systemAudio = systemAudio }

    public func status(of kind: PermissionKind) async -> PermissionStatus {
        switch kind {
        case .microphone:
            switch AVAudioApplication.shared.recordPermission {
            case .granted: .granted
            case .undetermined: .notDetermined
            default: .denied
            }
        // macOS does not say whether the question was ever asked.
        case .screenRecording: ScreenAccess.isGranted ? .granted : .notDetermined
        case .calendar: Self.map(EKEventStore.authorizationStatus(for: .event))
        case .reminders: Self.map(EKEventStore.authorizationStatus(for: .reminder))
        case .systemAudio: await systemAudio.status()
        }
    }

    public func request(_ kind: PermissionKind) async -> PermissionStatus {
        // The answer of the request itself: the status can still say "not yet" right after it.
        switch kind {
        case .microphone: await AVAudioApplication.requestRecordPermission() ? .granted : .denied
        case .calendar: (try? await EKEventStore().requestFullAccessToEvents()) == true ? .granted : .denied
        case .reminders: (try? await EKEventStore().requestFullAccessToReminders()) == true ? .granted : .denied
        case .systemAudio: await systemAudio.request()
        case .screenRecording: await requestScreen()
        }
    }

    private static func map(_ status: EKAuthorizationStatus) -> PermissionStatus {
        switch status {
        case .fullAccess: .granted
        // Adding without reading may still be raised to full access, with one more question.
        case .notDetermined, .writeOnly: .notDetermined
        default: .denied
        }
    }

    // MARK: - Screen

    /// macOS's question cannot allow it: its button leads to the switch in System Settings. It shows up once in the life
    /// of an app, and nothing tells whether it did, so this looks for it.
    private func requestScreen() async -> PermissionStatus {
        if ScreenAccess.isGranted { return .granted }
        let before = Set(ScreenWindow.onScreen().map(\.id)), wasInFront = await Self.isSettingsInFront
        if CGRequestScreenCaptureAccess() { return .granted }
        guard let sign = await firstSign(after: before, wasInFront: wasInFront) else {
            // Nothing came up: it was asked before, or this Mac does not let apps ask.
            await openSettings(for: .screenRecording)
            // Whoever asked looks for it as soon as this returns, and it may still be starting.
            for _ in 0..<15 where Self.settings == nil { try? await Task.sleep(for: .milliseconds(200)) }
            return .notDetermined
        }
        guard case .question(let window) = sign else { return .notDetermined }
        await untilGone(window)
        if ScreenAccess.isGranted { return .granted }
        // "Open System Settings" takes a moment to get there. "Deny" leads nowhere.
        for _ in 0..<10 {
            if await Self.isSettingsInFront { return .notDetermined }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return .denied
    }

    private enum Sign { case question(UInt32), settings }

    /// Two seconds are enough for macOS to show something.
    private func firstSign(after before: Set<UInt32>, wasInFront: Bool) async -> Sign? {
        for _ in 0..<13 {
            try? await Task.sleep(for: .milliseconds(150))
            if !wasInFront, await Self.isSettingsInFront { return .settings }
            if let window = ScreenWindow.onScreen().first(where: { !before.contains($0.id) && Self.isQuestion($0) }) {
                return .question(window.id)
            }
        }
        return nil
    }

    /// The question belongs to a helper of macOS whose name is not documented. It has the size of an alert, and no app
    /// of the person has it.
    private static func isQuestion(_ window: ScreenWindow) -> Bool {
        guard window.owner != ProcessInfo.processInfo.processIdentifier, window.alpha > 0,
              (220...640).contains(window.frame.width), (90...640).contains(window.frame.height)
        else { return false }
        return NSRunningApplication(processIdentifier: window.owner)?.activationPolicy != .regular
    }

    private func untilGone(_ window: UInt32) async {
        // Ten minutes: the question may stay while the person is in another room.
        for _ in 0..<1500 {
            if ScreenWindow.onScreen(id: window) == nil { return }
            try? await Task.sleep(for: .milliseconds(400))
        }
    }

    public func needsReopening(for kind: PermissionKind) async -> Bool {
        guard kind == .screenRecording else { return false }
        // Some versions of macOS let the running app in a few seconds later. Never in a loop: with the permission off,
        // each call would bring the question back.
        for wait in [Duration.milliseconds(400), .seconds(3)] {
            try? await Task.sleep(for: wait)
            if (try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)) != nil { return false }
        }
        return true
    }

    // MARK: - System Settings

    private static let settingsID = "com.apple.systempreferences"

    private static var settings: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: settingsID).first { !$0.isTerminated }
    }

    @MainActor private static var isSettingsInFront: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == settingsID
    }

    /// It quits when its window closes.
    public func isInSettings() async -> Bool { Self.settings != nil }

    public func openSettings(for kind: PermissionKind) async {
        let wasOpen = Self.settings != nil
        // Going back to the one that is open does not change who opened it.
        if !wasOpen { openedSettings.withLock { $0 = .now } }
        let anchor = switch kind {
        case .microphone: "Privacy_Microphone"
        case .systemAudio: "Privacy_AudioCapture"
        case .screenRecording: "Privacy_ScreenCapture"
        case .calendar: "Privacy_Calendars"
        case .reminders: "Privacy_Reminders"
        }
        guard await Self.open(anchor), !wasOpen else { return }
        // While it starts it may go to the last page it had and forget the link.
        Task {
            for wait in [350, 500] {
                try? await Task.sleep(for: .milliseconds(wait))
                _ = await Self.open(anchor)
            }
        }
    }

    @MainActor private static func open(_ anchor: String) -> Bool {
        let pages = ["com.apple.preference.security", "com.apple.settings.PrivacySecurity.extension"]
        for page in pages {
            if let url = URL(string: "x-apple.systempreferences:\(page)?\(anchor)"), NSWorkspace.shared.open(url) { return true }
        }
        return false
    }

    public func closeSettings() async {
        // The person may have closed that one and opened another.
        guard let settings = Self.settings, let launch = settings.launchDate, let opened = openedSettings.withLock({ $0 }),
              abs(launch.timeIntervalSince(opened)) < 10
        else { return }
        // With a sheet open it refuses, and then it is not in the way of anything.
        settings.terminate()
    }

    // MARK: - Changes

    public func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let signal = PrivacySignal {
                // The record is written a moment after it is announced.
                Task {
                    try? await Task.sleep(for: .milliseconds(100))
                    continuation.yield()
                }
            }
            let names = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didTerminateApplicationNotification]
            let tasks = names.map { name in
                Task {
                    let apps = NSWorkspace.shared.notificationCenter.notifications(named: name).map { note in
                        (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                    }
                    for await app in apps where app == Self.settingsID { continuation.yield() }
                }
            }
            continuation.onTermination = { _ in
                signal.stop()
                for task in tasks { task.cancel() }
            }
        }
    }
}

/// macOS tells its own processes when any permission changes. The name is not documented, so nothing depends on it: it
/// only makes a change show up sooner.
private final class PrivacySignal: Sendable {
    private let onChange: @Sendable () -> Void

    init(onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
        // The centre keeps the pointer, so the object stays alive until `stop()`.
        let pointer = Unmanaged.passRetained(self).toOpaque()
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), pointer,
            { _, observer, _, _, _ in
                guard let observer else { return }
                Unmanaged<PrivacySignal>.fromOpaque(observer).takeUnretainedValue().onChange()
            },
            "com.apple.tcc.access.changed" as CFString, nil, .deliverImmediately
        )
    }

    /// Only once.
    func stop() {
        let reference = Unmanaged.passUnretained(self)
        CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), reference.toOpaque())
        reference.release()
    }
}
