import AVFoundation
import Foundation

/// How loud the microphone is, for the strip that starts a recording: it says that the person will be heard before
/// it is too late. Nothing is kept or written.
///
/// The session lives on a queue of its own, because starting one can take a moment.
actor MicrophoneMeter {
    private let queue = DispatchSerialQueue(label: "app.nocthly.capture.meter")
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    private var session: AVCaptureSession?
    private var output: AVCaptureAudioDataOutput?

    /// Levels from 0 to 1, about twelve a second, for as long as someone reads them. It never asks for permission.
    nonisolated static func levels() -> AsyncStream<Float> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task.detached {
                let meter = MicrophoneMeter()
                guard await meter.start() else { return continuation.finish() }
                while !Task.isCancelled {
                    continuation.yield(await meter.level())
                    try? await Task.sleep(for: .milliseconds(80))
                }
                await meter.stop()
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Quiet speech already moves the bars, and room noise does not.
    nonisolated static func level(decibels: Float) -> Float {
        guard decibels.isFinite else { return 0 }
        return min(max((decibels + 52) / 46, 0), 1)
    }

    private func start() -> Bool {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              let device = AVCaptureDevice.default(for: .audio), let input = try? AVCaptureDeviceInput(device: device)
        else { return false }
        let session = AVCaptureSession()
        let output = AVCaptureAudioDataOutput()
        guard session.canAddInput(input), session.canAddOutput(output) else { return false }
        session.addInput(input)
        session.addOutput(output)
        session.startRunning()
        self.session = session
        self.output = output
        return true
    }

    private func level() -> Float {
        let channels = output?.connections.first?.audioChannels ?? []
        return channels.map { Self.level(decibels: $0.averagePowerLevel) }.max() ?? 0
    }

    private func stop() {
        session?.stopRunning()
        session = nil
        output = nil
    }
}
