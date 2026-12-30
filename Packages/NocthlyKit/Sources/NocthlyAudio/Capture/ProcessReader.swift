import AppKit
import CoreAudio
import Darwin

/// Reads the processes that use audio and finds out which app each one works for.
struct ProcessReader: Sendable {
    private struct Identity: Hashable {
        var pid: Int32
        var bundleID: String?
    }

    /// Kept between readings: looking an owner up is the expensive part and it never changes.
    private var owners: [Identity: String?] = [:]

    mutating func read() -> [AudioProcess] {
        var known: [Identity: String?] = [:]
        let processes = AudioObject.system.objects(kAudioHardwarePropertyProcessObjectList).compactMap {
            object -> AudioProcess? in
            guard let pid = object.read(kAudioProcessPropertyPID, pid_t(-1)), pid > 0 else { return nil }
            let bundleID = object.string(kAudioProcessPropertyBundleID)
            let identity = Identity(pid: pid, bundleID: bundleID)
            let owner = owners[identity] ?? Self.owner(of: pid)
            known[identity] = .some(owner)
            return AudioProcess(
                id: object.id, pid: pid, bundleID: bundleID, owner: owner == bundleID ? nil : owner,
                isRunningInput: object.flag(kAudioProcessPropertyIsRunningInput),
                isRunningOutput: object.flag(kAudioProcessPropertyIsRunningOutput)
            )
        }
        owners = known
        return processes
    }

    private static func owner(of pid: pid_t) -> String? {
        for candidate in [responsiblePID(for: pid), parentPID(of: pid)] {
            guard let candidate, candidate > 1, candidate != pid else { continue }
            if let bundleID = NSRunningApplication(processIdentifier: candidate)?.bundleIdentifier { return bundleID }
        }
        return nil
    }

    private typealias ResponsibilityFunction = @convention(c) (pid_t) -> pid_t

    /// XPC services such as WebKit's media process are children of launchd, and only this function names their app.
    /// It is not in the SDK, so its absence is a normal case: the parent process is asked instead.
    private static func responsiblePID(for pid: pid_t) -> pid_t? {
        let everyImage = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(everyImage, "responsibility_get_pid_responsible_for_pid") else { return nil }
        let result = unsafeBitCast(symbol, to: ResponsibilityFunction.self)(pid)
        return result > 0 ? result : nil
    }

    private static func parentPID(of pid: pid_t) -> pid_t? {
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&query, UInt32(query.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }
}
