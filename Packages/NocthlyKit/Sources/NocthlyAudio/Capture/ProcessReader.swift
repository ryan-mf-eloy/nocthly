import AppKit
import CoreAudio
import Darwin
import Security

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
            let owner = owners[identity] ?? Self.owner.find(for: pid, bundleID)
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

    private static let owner = ProcessOwner(
        path: bundlePath, bundleID: { Bundle(path: $0)?.bundleIdentifier }, parent: parentPID,
        app: { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }, responsible: responsibility
    )

    @Sendable private static func bundlePath(of pid: pid_t) -> String? {
        var code: SecCode?, file: SecStaticCode?, url: CFURL?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: pid] as CFDictionary, [], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
              SecCodeCopyPath(file, [], &url) == errSecSuccess
        else { return nil }
        return (url as URL?)?.path(percentEncoded: false)
    }

    @Sendable private static func parentPID(of pid: pid_t) -> pid_t? {
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&query, UInt32(query.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }

    private typealias ResponsibilityFunction = @convention(c) @Sendable (pid_t) -> pid_t

    /// Private: Apple documents the responsible process only for Endpoint Security clients, which need an entitlement and run
    /// as root. It is the only thing that names the app behind a WebKit service, so it is asked last, and it may be gone.
    private static let responsibility: (@Sendable (pid_t) -> pid_t?)? = {
        let everyImage = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(everyImage, "responsibility_get_pid_responsible_for_pid") else { return nil }
        let function = unsafeBitCast(symbol, to: ResponsibilityFunction.self)
        return { function($0) }
    }()
}
