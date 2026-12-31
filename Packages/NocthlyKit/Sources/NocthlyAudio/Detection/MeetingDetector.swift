import AppKit
import CoreAudio
import Foundation
import NocthlyCore

/// Notices calls by which apps use the microphone and by the peer connections browsers announce.
///
/// It sleeps until an app starts or stops using audio, or opens. The peer connections cannot be observed, so they are
/// read every few seconds, but only while a call is running or likely.
public struct MeetingDetector: MeetingDetecting {
    public init() {}

    public func meetings() -> AsyncStream<DetectedMeeting?> {
        AsyncStream { continuation in
            let task = Task(priority: .utility) {
                await Self.watch { continuation.yield($0) }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func watch(_ announce: (DetectedMeeting?) -> Void) async {
        let signals = CaptureSignals()
        let hasChanged = MutexBox(true)
        let wake = { @Sendable in
            hasChanged.withLock { $0 = true }
            signals.send()
        }
        var activity = AudioActivity(onChange: wake)
        let center = NSWorkspace.shared.notificationCenter
        let launches = center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: nil) { _ in wake() }
        defer { center.removeObserver(launches) }

        var reader = CallSnapshotReader()
        var debouncer = CallDebouncer()
        var pace = CallPace()
        let start = ContinuousClock.now
        var timer: Task<Void, Never>?
        defer { timer?.cancel() }
        signals.send()

        for await _ in signals.stream {
            let time = (ContinuousClock.now - start) / .seconds(1)
            let isNews = hasChanged.withLock { changed in
                defer { changed = false }
                return changed
            }
            if isNews {
                pace.somethingChanged(at: time)
                activity.follow()
            }
            let snapshot = reader.read()
            for change in debouncer.update(CallFinder.find(in: snapshot, current: debouncer.current), at: time) {
                switch change {
                case .ended: announce(nil)
                case .started(var meeting):
                    meeting.title = CallSnapshotReader.title(of: meeting)
                    announce(meeting)
                }
            }
            timer?.cancel()
            timer = pace.pause(
                at: time, isLikely: debouncer.isFollowing || CallFinder.mayStart(in: snapshot),
                deadline: debouncer.nextDeadline(after: time)
            ).map { pause in
                Task {
                    guard (try? await Task.sleep(for: .seconds(pause))) != nil else { return }
                    signals.send()
                }
            }
        }
    }
}

/// Tells when a device or a process starts or stops using audio, and when one comes or goes.
private struct AudioActivity {
    private struct Source: Hashable {
        var object: AudioObject
        var selector: AudioObjectPropertySelector
    }

    private static let lists = [kAudioHardwarePropertyProcessObjectList, kAudioHardwarePropertyDevices]

    private let onChange: @Sendable () -> Void
    private var listeners: [Source: PropertyListener] = [:]

    init(onChange: @escaping @Sendable () -> Void) { self.onChange = onChange }

    /// Call it after every change: the devices and the processes may be others.
    mutating func follow() {
        let processes = AudioObject.system.objects(kAudioHardwarePropertyProcessObjectList)
        let devices = AudioObject.system.objects(kAudioHardwarePropertyDevices)
        var wanted = Set(Self.lists.map { Source(object: .system, selector: $0) })
        // A device only tells of its first and its last user. The processes tell of the ones in between.
        for device in devices { wanted.insert(Source(object: device, selector: kAudioDevicePropertyDeviceIsRunningSomewhere)) }
        for process in processes {
            wanted.insert(Source(object: process, selector: kAudioProcessPropertyIsRunningInput))
            wanted.insert(Source(object: process, selector: kAudioProcessPropertyIsRunningOutput))
        }
        listeners = listeners.filter { wanted.contains($0.key) }
        for source in wanted where listeners[source] == nil {
            listeners[source] = PropertyListener(source.object, source.selector, onChange: onChange)
        }
    }
}
