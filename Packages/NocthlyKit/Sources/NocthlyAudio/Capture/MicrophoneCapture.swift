import AVFAudio
import CoreAudio
import Foundation

/// Listens to the default input device.
///
/// Without voice processing: it lowers the volume of every other app, the meeting included.
actor MicrophoneCapture {
    private static let attempts = 5

    private let ring: SampleRing
    private let report: @Sendable (CaptureEvent) -> Void
    private let signals = CaptureSignals()
    private let queue = DispatchSerialQueue(label: "app.nocthly.audio.microphone", qos: .userInitiated)

    private var engine: AVAudioEngine?
    private var observer: (any NSObjectProtocol)?
    private var input: AudioObject?

    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    init(ring: SampleRing, report: @escaping @Sendable (CaptureEvent) -> Void) {
        self.ring = ring
        self.report = report
    }

    /// Captures until the task is cancelled. Throws when the microphone cannot be opened; a missing one is waited for.
    func run() async throws {
        defer { tearDown() }
        let listener = PropertyListener(.system, kAudioHardwarePropertyDefaultInputDevice) { [signals] in signals.send() }
        defer { withExtendedLifetime(listener) {} }
        let ticker = Task { [signals] in await signals.tick() }
        defer { ticker.cancel() }

        var stall = StallWatch()
        var failures = 0
        var isMissing = false
        var deliveries = ring.deliveries
        var last = SuspendingClock.now
        signals.send()

        for await _ in signals.stream {
            let now = SuspendingClock.now
            let elapsed = (now - last) / .seconds(1)
            last = now

            guard let current = AudioObject.system.device(kAudioHardwarePropertyDefaultInputDevice) else {
                tearDown()
                if !isMissing { report(.noInputDevice) }
                isMissing = true
                continue
            }
            isMissing = false

            // The engine stops itself when its device changes format or goes away.
            if let engine, engine.isRunning, input == current {
                let isDelivering = ring.deliveries != deliveries
                deliveries = ring.deliveries
                switch stall.observe(delivered: isDelivering, isAppPlaying: true, elapsed: elapsed) {
                case .none: continue
                case .giveUp: report(.microphoneStopped); continue
                case .rebuild: break
                }
            } else if engine != nil {
                // Several changes arrive together when a headset connects.
                try? await Task.sleep(for: .milliseconds(200))
                if Task.isCancelled { return }
            }

            do {
                tearDown()
                try build(for: current)
                failures = 0
                report(.started)
            } catch {
                failures += 1
                if failures >= Self.attempts { throw error }
                // Changes can arrive in bursts, and each one would use up an attempt.
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func build(for device: AudioObject) throws {
        let engine = AVAudioEngine()
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        // Installing a tap with an empty format raises an exception that Swift cannot catch.
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw AudioHardwareError(operation: "Read microphone format", status: kAudioDeviceUnsupportedFormatError)
        }
        node.installTap(onBus: 0, bufferSize: 2_048, format: nil, block: Self.callback(ring: ring))
        engine.prepare()
        do {
            try engine.start()
        } catch {
            node.removeTap(onBus: 0)
            throw error
        }
        self.engine = engine
        input = device
        observer = Self.observeChanges(of: engine, signals: signals)
    }

    private func tearDown() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        input = nil
        guard let engine else { return }
        self.engine = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    // Both closures are made outside the actor: formed inside it, they would check for the actor's executor on
    // somebody else's thread and stop the app.

    private nonisolated static func observeChanges(of engine: AVAudioEngine, signals: CaptureSignals) -> any NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { _ in
            signals.send()
        }
    }

    private nonisolated static func callback(ring: SampleRing) -> AVAudioNodeTapBlock {
        { buffer, time in
            guard let data = buffer.floatChannelData else { return }
            let channels = Int(buffer.format.channelCount)
            let format = CaptureFormat(sampleRate: buffer.format.sampleRate, isRawArray: channels > 2)
            let hostTime = time.isHostTimeValid ? time.hostTime : mach_absolute_time()
            ring.write(frames: Int(buffer.frameLength), format: format, hostTime: hostTime) { output, range in
                ChannelMix.microphone(channels: channels).copy(
                    range, channels: channels, stride: buffer.stride, to: output
                ) { UnsafePointer(data[$0]) }
            }
        }
    }
}
