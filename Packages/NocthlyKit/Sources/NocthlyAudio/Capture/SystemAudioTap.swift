import AudioToolbox
import CoreAudio
import Foundation
import NocthlyCore

/// Listens to what other apps play, through a process tap inside a private aggregate device.
///
/// The permission is asked for before, by `SystemAudioPermission`: an open question would block this one. It runs on a
/// queue of its own anyway, because Core Audio may take its time.
actor SystemAudioTap {
    private struct Device {
        var plan: TapPlanner.Plan
        var route: OutputRoute?
        var sampleRate: Double
        var tap: AudioObject
        var aggregate: AudioObject
        var procedure: AudioDeviceIOProcID?
        var listeners: [PropertyListener] = []

        /// Whether the route it was built for still exists.
        var isCurrent: Bool {
            aggregate.isAlive && aggregate.sampleRate == sampleRate && OutputRoute.current == route
        }
    }

    /// Failures in a row before giving up. Devices often refuse for a moment while the route changes.
    private static let attempts = 5
    /// How long the app may have no audio process before the person is told.
    private static let patience: TimeInterval = 15

    private let ring: SampleRing
    private let permission: SystemAudioPermission
    private let microphoneOpenings: AsyncStream<Void>
    private let report: @Sendable (CaptureEvent) -> Void
    private let signals = CaptureSignals()
    private let queue = DispatchSerialQueue(label: "app.nocthly.audio.tap", qos: .userInitiated)
    private let callbackQueue = DispatchQueue(label: "app.nocthly.audio.tap.io", qos: .userInteractive)

    private var planner: TapPlanner
    private var reader = ProcessReader()
    private var device: Device?

    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    /// - Parameters:
    ///   - app: bundle id of the app to hear; `nil` hears everything but this process.
    ///   - microphoneOpenings: tells when this app's own microphone opened.
    init(
        app: String?, ring: SampleRing, permission: SystemAudioPermission, microphoneOpenings: AsyncStream<Void>,
        report: @escaping @Sendable (CaptureEvent) -> Void
    ) {
        planner = TapPlanner(app: app, ownPID: ProcessInfo.processInfo.processIdentifier)
        self.ring = ring
        self.permission = permission
        self.microphoneOpenings = microphoneOpenings
        self.report = report
    }

    /// Captures until the task is cancelled. Throws when the tap cannot be built.
    func run() async throws {
        defer { tearDown() }
        let changed: @Sendable () -> Void = { [signals] in signals.send() }
        let listeners = [
            PropertyListener(.system, kAudioHardwarePropertyDefaultOutputDevice, onChange: changed),
            PropertyListener(.system, kAudioHardwarePropertyProcessObjectList, onChange: changed),
        ]
        defer { withExtendedLifetime(listeners) {} }
        let ticker = Task { [signals] in await signals.tick() }
        // A tap made while the permission was off stays silent after it is turned on.
        let wasGranted = MutexBox(false)
        let grants = Task { [permission, signals] in
            for await _ in permission.granted() {
                wasGranted.withLock { $0 = true }
                signals.send()
            }
        }
        let hasMicrophoneOpened = MutexBox(false)
        let openings = Task { [microphoneOpenings, signals] in
            for await _ in microphoneOpenings {
                hasMicrophoneOpened.withLock { $0 = true }
                signals.send()
            }
        }
        defer {
            ticker.cancel()
            grants.cancel()
            openings.cancel()
        }

        var silence = SilenceWatch()
        var stall = StallWatch()
        var failures = 0
        // `nil` once it was heard or the person was told.
        var waited: TimeInterval? = 0
        var isProven = false
        var hasBuilt = false
        var deliveries = ring.deliveries
        var last = SuspendingClock.now
        signals.send()

        for await _ in signals.stream {
            let now = SuspendingClock.now
            let elapsed = (now - last) / .seconds(1)
            last = now

            let processes = reader.read()
            let plan = planner.plan(for: processes)
            if plan == .wait, device == nil {
                waited = waited.map { $0 + elapsed }
                if let time = waited, time >= Self.patience {
                    waited = nil
                    report(.waitingForApp)
                }
                continue
            }

            if !isProven, ring.hasSound {
                isProven = true
                Task { [permission] in await permission.confirm() }
            }

            let isStale = wasGranted.withLock { flag in
                defer { flag = false }
                return flag && !isProven
            }
            // Opening a headset's microphone takes it to its call profile, and a tap made before that goes silent without
            // an error. The one there is keeps listening until the change is over, and then another one takes its place.
            let hasOpened = hasMicrophoneOpened.withLock { flag in
                defer { flag = false }
                return flag
            }
            var isFromBefore = false
            if hasOpened, device != nil, Self.isHeadsetInUse {
                guard (try? await settleRoute()) != nil else { return }
                isFromBefore = true
            }
            let isRouteCurrent = !isStale && !isFromBefore && device?.isCurrent ?? false
            // The first tap does not wait: nothing changed yet, and somebody may be speaking.
            var mustSettle = !isRouteCurrent && !isFromBefore && hasBuilt
            if let device, isRouteCurrent, !TapPlanner.needsRebuild(from: device.plan, to: plan) {
                let isPlaying = planner.isPlaying(processes)
                let isDelivering = ring.deliveries != deliveries
                deliveries = ring.deliveries
                switch silence.observe(heardSound: ring.hasSound, isAppPlaying: isPlaying, elapsed: elapsed) {
                case .none: break
                case .onlySilence: report(.onlySilence)
                case .soundAfterAll: report(.started)
                }
                switch stall.observe(delivered: isDelivering, isAppPlaying: isPlaying, elapsed: elapsed) {
                case .none: continue
                case .giveUp: report(.systemAudioStopped); continue
                case .rebuild:
                    planner.onlyPlaying = true
                    mustSettle = true
                }
            }

            do {
                try await rebuild(settling: mustSettle)
                hasBuilt = true
                failures = 0
                if device != nil {
                    waited = nil
                    report(.started)
                }
            } catch is CancellationError {
                return
            } catch {
                failures += 1
                if failures >= Self.attempts { throw error }
                // Changes can arrive in bursts, and each one would use up an attempt.
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    /// - Parameter settling: waits for the output route first. A new process of the app needs no wait, and every moment
    ///   without a tap is lost.
    private func rebuild(settling: Bool) async throws {
        tearDown()
        if settling { try await settleRoute() }
        let plan = planner.plan(for: reader.read())
        guard plan != .wait else { return }
        try build(plan)
    }

    private func settleRoute() async throws {
        var settle = RouteSettle()
        let start = SuspendingClock.now
        while !settle.observe(OutputRoute.current, at: (SuspendingClock.now - start) / .seconds(1)) {
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Whether the microphone in use is that of a headset that also plays.
    private static var isHeadsetInUse: Bool {
        OutputRoute.current?.isBluetooth == true
            && AudioObject.system.device(kAudioHardwarePropertyDefaultInputDevice)?.isBluetooth == true
    }

    private func build(_ plan: TapPlanner.Plan) throws {
        let description: CATapDescription
        switch plan {
        case .wait: return
        case .processes(let ids): description = CATapDescription(stereoMixdownOfProcesses: ids.sorted())
        case .everythingExcept(let ids): description = CATapDescription(stereoGlobalTapButExcludeProcesses: ids.sorted())
        }
        description.name = "Nocthly"
        description.uuid = UUID()
        description.isPrivate = true

        var tapID = AudioObjectID(kAudioObjectUnknown)
        try AudioHardwareError.check(AudioHardwareCreateProcessTap(description, &tapID), "Create process tap")
        let tap = AudioObject(id: tapID)

        // Only the tap: with an output or input device inside, the aggregate would drag that device's clock and
        // microphone along.
        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Nocthly",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: description.uuid.uuidString,
                    kAudioSubTapDriftCompensationKey: true,
                ] as [String: Any],
            ],
        ]
        var aggregateID = AudioObjectID(kAudioObjectUnknown)
        do {
            try AudioHardwareError.check(
                AudioHardwareCreateAggregateDevice(settings as CFDictionary, &aggregateID), "Create aggregate device"
            )
        } catch {
            AudioHardwareDestroyProcessTap(tapID)
            throw error
        }
        let aggregate = AudioObject(id: aggregateID)

        // From here on tearDown() undoes everything, also when a later step fails.
        // The tap's own format always claims 48 kHz; the aggregate knows the real rate.
        let rate = aggregate.sampleRate
        let route = OutputRoute.current
        device = Device(plan: plan, route: route, sampleRate: rate, tap: tap, aggregate: aggregate)
        do {
            guard rate > 0 else {
                throw AudioHardwareError(operation: "Read sample rate", status: kAudioHardwareUnspecifiedError)
            }
            let format = tap.read(kAudioTapPropertyFormat, AudioStreamBasicDescription())
            guard let format, format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32 else {
                throw AudioHardwareError(operation: "Read tap format", status: kAudioDeviceUnsupportedFormatError)
            }
            let block = Self.callback(ring: ring, format: CaptureFormat(sampleRate: rate))
            var procedure: AudioDeviceIOProcID?
            try AudioHardwareError.check(
                AudioDeviceCreateIOProcIDWithBlock(&procedure, aggregateID, callbackQueue, block), "Create audio callback"
            )
            device?.procedure = procedure
            try AudioHardwareError.check(AudioDeviceStart(aggregateID, procedure), "Start audio device")
            let changed: @Sendable () -> Void = { [signals] in signals.send() }
            device?.listeners = [
                PropertyListener(aggregate, kAudioDevicePropertyNominalSampleRate, onChange: changed),
                PropertyListener(aggregate, kAudioDevicePropertyDeviceIsAlive, onChange: changed),
            ]
            if let output = route.map({ AudioObject(id: $0.device) }) {
                device?.listeners.append(PropertyListener(output, kAudioDevicePropertyNominalSampleRate, onChange: changed))
            }
        } catch {
            tearDown()
            throw error
        }
    }

    private func tearDown() {
        guard var device else { return }
        self.device = nil
        device.listeners = []
        if let procedure = device.procedure {
            AudioDeviceStop(device.aggregate.id, procedure)
            AudioDeviceDestroyIOProcID(device.aggregate.id, procedure)
        }
        AudioHardwareDestroyAggregateDevice(device.aggregate.id)
        AudioHardwareDestroyProcessTap(device.tap.id)
    }

    /// Made outside the actor: a closure formed inside it would check for the actor's executor on the audio thread
    /// and stop the app.
    private nonisolated static func callback(ring: SampleRing, format: CaptureFormat) -> AudioDeviceIOBlock {
        { _, input, inputTime, _, _ in
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let first = buffers.first, first.mData != nil, first.mNumberChannels > 0 else { return }
            let interleaved = Int(first.mNumberChannels)
            let frames = Int(first.mDataByteSize) / (MemoryLayout<Float>.size * interleaved)
            // Stereo comes as one interleaved buffer; one buffer per channel is just as legal.
            let channels = buffers.count == 1 ? interleaved : buffers.count
            for buffer in buffers where buffer.mData == nil || buffer.mDataByteSize < first.mDataByteSize { return }
            let hostTime = inputTime.pointee.mFlags.contains(.hostTimeValid)
                ? inputTime.pointee.mHostTime : mach_absolute_time()
            ring.write(frames: frames, format: format, hostTime: hostTime) { output, range in
                ChannelMix.average.copy(
                    range, channels: channels, stride: interleaved, to: output
                ) { channel in
                    let buffer = buffers.count == 1 ? first : buffers[channel]
                    let samples = buffer.mData?.assumingMemoryBound(to: Float.self)
                    return UnsafePointer(samples?.advanced(by: buffers.count == 1 ? channel : 0))
                }
            }
        }
    }
}
