import AVFoundation
import NocthlyCore

/// Fills a ring with the audio of one source.
protocol AudioCapturing: Sendable {
    /// Captures until the task is cancelled; throws when the source cannot be opened.
    func capture(
        _ source: AudioSource, into ring: SampleRing, report: @escaping @Sendable (CaptureEvent) -> Void
    ) async throws
}

enum CaptureFailure: Error { case microphoneDenied }

/// The microphone for the person and a tap for everybody else.
struct MeetingCapture: AudioCapturing {
    /// Bundle id of the app to hear; `nil` hears everything but this process.
    let app: String?

    func capture(
        _ source: AudioSource, into ring: SampleRing, report: @escaping @Sendable (CaptureEvent) -> Void
    ) async throws {
        switch source {
        case .me:
            guard await AVCaptureDevice.requestAccess(for: .audio) else { throw CaptureFailure.microphoneDenied }
            try Task.checkCancellation()
            report(.opening)
            try await MicrophoneCapture(ring: ring, report: report).run()
        case .others:
            report(.opening)
            try await SystemAudioTap(app: app, ring: ring, report: report).run()
        }
    }
}
