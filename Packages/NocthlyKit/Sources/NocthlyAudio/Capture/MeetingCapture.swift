import AVFAudio
import NocthlyCore

/// Fills a ring with the audio of one source.
protocol AudioCapturing: Sendable {
    /// Captures until the task is cancelled; throws when the source cannot be opened.
    func capture(
        _ source: AudioSource, into ring: SampleRing, report: @escaping @Sendable (CaptureEvent) -> Void
    ) async throws
}

/// The microphone for the person and a tap for everybody else.
struct MeetingCapture: AudioCapturing {
    /// Bundle id of the app to hear; `nil` hears everything but this process.
    let app: String?
    let permission: SystemAudioPermission

    func capture(
        _ source: AudioSource, into ring: SampleRing, report: @escaping @Sendable (CaptureEvent) -> Void
    ) async throws {
        switch source {
        case .me:
            if await !AVAudioApplication.requestRecordPermission() {
                // The warning has a button that leads to the switch, and nothing tells when it was turned on.
                report(.microphoneDenied)
                while AVAudioApplication.shared.recordPermission != .granted { try await Task.sleep(for: .seconds(2)) }
            }
            try Task.checkCancellation()
            report(.opening)
            try await MicrophoneCapture(ring: ring, report: report).run()
        case .others:
            // Here and not in the tap: the question must not come up inside the app.
            if await permission.prepare() == .notDetermined {
                // Nobody answered. The warning has a button that asks again.
                report(.notAllowed)
                for await _ in permission.granted() { break }
            }
            // After a no the tap starts anyway: it is silent, and its watch notices when the no was not true any more.
            try Task.checkCancellation()
            report(.opening)
            try await SystemAudioTap(app: app, ring: ring, permission: permission, report: report).run()
        }
    }
}
