import CoreAudio
import Foundation
import NocthlyCore

/// Whether the sound of other apps may be recorded, asked and checked from a second copy of the app that does nothing
/// else and leaves at once.
///
/// Only a tap that starts makes macOS ask. When nobody answers within a minute, Core Audio stops working in the process
/// that started it: in the app that would be the end of every meeting until it is opened again. macOS takes the second
/// copy for the app itself, so the question carries its name and its words.
public actor SystemAudioPermission: SystemAudioAccess {
    /// Tells the second copy what it is there for.
    public static let argument = "--check-system-audio"

    private static let key = "systemAudioPermission"
    /// Often enough to follow a switch the person is about to turn on. Each look is a process.
    private static let freshness = Duration.seconds(2)

    private var running: Task<PermissionStatus, Never>?
    private var checkedAt: ContinuousClock.Instant?
    private let grants = ChangeBroadcaster<Void>()

    public init() {}

    /// Never makes macOS ask: before the first question this only says that there was none.
    public func status() async -> PermissionStatus {
        guard let known = remembered else { return .notDetermined }
        if let checkedAt, checkedAt.duration(to: .now) < Self.freshness { return known }
        return await check()
    }

    public func request() async -> PermissionStatus { await check() }

    /// It was given while a meeting was going on. A tap made before that stays silent.
    nonisolated func granted() -> AsyncStream<Void> { grants.stream() }

    /// Asks before the first tap of a meeting, or the question would come up inside the app.
    func prepare() async -> PermissionStatus {
        if let remembered { return remembered }
        return await check()
    }

    /// Sound of another app arrived, and there is no better proof.
    func confirm() { remember(.granted) }

    private var remembered: PermissionStatus? {
        UserDefaults.standard.string(forKey: Self.key).flatMap(PermissionStatus.init)
    }

    private func remember(_ status: PermissionStatus) {
        guard status != remembered else { return }
        UserDefaults.standard.set(status.rawValue, forKey: Self.key)
        if status == .granted { grants.send(()) }
    }

    private func check() async -> PermissionStatus {
        if let running { return await running.value }
        let task = Task { await Self.askCopy() }
        running = task
        let status = await task.value
        running = nil
        checkedAt = .now
        switch status {
        case .granted, .denied: remember(status)
        // A check that failed changes nothing about what is known.
        case .unknown: return remembered ?? .unknown
        case .notDetermined: break
        }
        return status
    }

    // MARK: - The second copy

    /// How it leaves.
    private enum Answer: Int32 {
        case granted = 0, denied = 10, unanswered = 11, failed = 12

        var status: PermissionStatus {
            switch self {
            case .granted: .granted
            case .denied: .denied
            case .unanswered: .notDetermined
            case .failed: .unknown
            }
        }
    }

    private static func askCopy() async -> PermissionStatus {
        guard let program = Bundle.main.executableURL else { return .unknown }
        let process = Process()
        process.executableURL = program
        process.arguments = [argument]
        let code = await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch {
                process.terminationHandler = nil
                continuation.resume(returning: Answer.failed.rawValue)
            }
        }
        return (Answer(rawValue: code) ?? .failed).status
    }

    /// What the second copy does. It ends the process.
    public static func answerAndExit() -> Never {
        // Core Audio waits for the person and cannot be told to stop, so the process ends around it. The app then offers
        // to ask again.
        DispatchQueue.global().asyncAfter(deadline: .now() + 55) { exit(Answer.unanswered.rawValue) }
        exit(tryTap().rawValue)
    }

    private static func tryTap() -> Answer {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.name = "Nocthly"
        description.uuid = UUID()
        description.isPrivate = true
        var tap = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return .failed }
        defer { AudioHardwareDestroyProcessTap(tap) }

        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Nocthly",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        var device = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateAggregateDevice(settings as CFDictionary, &device) == noErr else { return .failed }
        defer { AudioHardwareDestroyAggregateDevice(device) }

        // Here macOS asks, the first time, and this waits for the answer.
        var procedure: AudioDeviceIOProcID?
        let queue = DispatchQueue(label: "app.nocthly.audio.check")
        guard AudioDeviceCreateIOProcIDWithBlock(&procedure, device, queue, { _, _, _, _, _ in }) == noErr else { return .failed }
        defer { if let procedure { AudioDeviceDestroyIOProcID(device, procedure) } }
        return canChange(tap) ? .granted : .denied
    }

    /// macOS has no call that tells. Without the permission it does not let the description of the tap be written, not
    /// even with what was just read from it.
    private static func canChange(_ tap: AudioObjectID) -> Bool {
        var address = AudioObject.address(kAudioTapPropertyDescription)
        var size = UInt32(MemoryLayout<Unmanaged<CATapDescription>?>.size)
        var description: Unmanaged<CATapDescription>?
        let isRead = withUnsafeMutablePointer(to: &description) {
            AudioObjectGetPropertyData(tap, &address, 0, nil, &size, $0) == noErr
        }
        guard isRead, let object = description?.takeRetainedValue() else { return false }
        var pointer = Unmanaged.passUnretained(object).toOpaque()
        return withExtendedLifetime(object) {
            AudioObjectSetPropertyData(tap, &address, 0, nil, UInt32(MemoryLayout<UnsafeMutableRawPointer>.size), &pointer) == noErr
        }
    }
}
