import AppKit
import AVFoundation
import CoreGraphics
import EventKit
import NocthlyCore
import Speech

public struct SystemPermissions: PermissionsService {
    public init() {}

    public func status(of kind: PermissionKind) async -> PermissionStatus {
        switch kind {
        case .microphone:
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized: .granted
            case .notDetermined: .notDetermined
            default: .denied
            }
        case .speechRecognition:
            switch SFSpeechRecognizer.authorizationStatus() {
            case .authorized: .granted
            case .notDetermined: .notDetermined
            default: .denied
            }
        case .screenRecording:
            // macOS does not say whether the question was ever asked.
            CGPreflightScreenCaptureAccess() ? .granted : .notDetermined
        case .calendar: Self.map(EKEventStore.authorizationStatus(for: .event))
        case .reminders: Self.map(EKEventStore.authorizationStatus(for: .reminder))
        case .systemAudio: .unknown
        }
    }

    public func request(_ kind: PermissionKind) async -> PermissionStatus {
        if await status(of: kind) == .denied {
            await openSettings(for: kind)
            return .denied
        }
        switch kind {
        case .microphone:
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        case .speechRecognition:
            _ = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
        case .screenRecording:
            // Prompts the first time only; later the person has to use Settings.
            if !CGRequestScreenCaptureAccess() { await openSettings(for: kind) }
        case .calendar:
            _ = try? await EKEventStore().requestFullAccessToEvents()
        case .reminders:
            _ = try? await EKEventStore().requestFullAccessToReminders()
        case .systemAudio:
            await openSettings(for: kind)
        }
        return await status(of: kind)
    }

    public func openSettings(for kind: PermissionKind) async {
        let pane = switch kind {
        case .microphone: "Privacy_Microphone"
        case .systemAudio: "Privacy_AudioCapture"
        case .speechRecognition: "Privacy_SpeechRecognition"
        case .screenRecording: "Privacy_ScreenCapture"
        case .calendar: "Privacy_Calendars"
        case .reminders: "Privacy_Reminders"
        }
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        await MainActor.run { _ = NSWorkspace.shared.open(url) }
    }

    private static func map(_ status: EKAuthorizationStatus) -> PermissionStatus {
        switch status {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }
}
