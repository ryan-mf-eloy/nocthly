#if os(macOS)
import CoreAudio
import Foundation
import NocthlyCore

/// Tells when one of the players begins to make a sound, and when it stops. macOS says it of every process that uses
/// audio, without a permission and without hearing anything. It sleeps between two changes.
final class SoundWatch: Sendable {
    private struct State {
        var isOn = false
        var list: PropertyListener?
        var listeners: [AudioObjectID: PropertyListener] = [:]
        var sounding: Set<ScriptablePlayer> = []
    }

    private let onChange: @Sendable (ScriptablePlayer, Bool) -> Void
    private let state = MutexBox(State())
    /// Core Audio calls on a thread of its own, where nothing should take long.
    private let queue = DispatchQueue(label: "app.nocthly.sound-watch", qos: .utility)

    init(onChange: @escaping @Sendable (ScriptablePlayer, Bool) -> Void) { self.onChange = onChange }

    func start() {
        queue.async { [self] in
            let wake: @Sendable () -> Void = { [weak self] in self?.wake() }
            state.withLock {
                $0.isOn = true
                $0.list = PropertyListener(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList, onChange: wake)
            }
            read()
        }
    }

    func stop() {
        queue.async { [self] in state.withLock { $0 = State() } }
    }

    private func wake() { queue.async { [weak self] in self?.read() } }

    private func read() {
        guard state.withLock({ $0.isOn }) else { return }
        // The processes that come and go change the list, so the ones to listen to are chosen again each time.
        var players: [AudioObjectID: ScriptablePlayer] = [:]
        for process in Self.processes() {
            players[process] = MediaApps.visible(bundleID: Self.bundleID(of: process), parentID: nil).flatMap(ScriptablePlayer.init)
        }
        let wake: @Sendable () -> Void = { [weak self] in self?.wake() }
        state.withLock { [players] state in
            state.listeners = state.listeners.filter { players[$0.key] != nil }
            for process in players.keys where state.listeners[process] == nil {
                state.listeners[process] = PropertyListener(process, kAudioProcessPropertyIsRunningOutput, onChange: wake)
            }
        }
        // Read once they are listened to, or a change in between would be missed.
        let sounding = Set(players.filter { Self.isSounding($0.key) }.values)
        let before = state.withLock { state in
            defer { state.sounding = sounding }
            return state.sounding
        }
        for player in sounding.subtracting(before) { onChange(player, true) }
        for player in before.subtracting(sounding) { onChange(player, false) }
    }

    // MARK: - Asking Core Audio

    fileprivate static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func processes() -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = Self.address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: AudioObjectID(kAudioObjectUnknown), count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        // The list can get shorter between the two calls.
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func bundleID(of process: AudioObjectID) -> String? {
        var address = Self.address(kAudioProcessPropertyBundleID), size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(process, &address, 0, nil, &size, $0) }
        // The caller owns the strings that Core Audio gives.
        return status == noErr ? value?.takeRetainedValue() as String? : nil
    }

    private static func isSounding(_ process: AudioObjectID) -> Bool {
        var address = Self.address(kAudioProcessPropertyIsRunningOutput), size = UInt32(MemoryLayout<UInt32>.size), value: UInt32 = 0
        return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr && value != 0
    }
}

/// Calls back when a property changes, for as long as it exists.
///
/// The C functions, because a listener block added from Swift cannot be removed: each bridging makes another block. The
/// callback gets a number and not a pointer, since it may still run while the listener goes away.
private final class PropertyListener: Sendable {
    private struct Registry {
        var last = 0
        var handlers: [Int: @Sendable () -> Void] = [:]
    }

    private static let registry = MutexBox(Registry())

    private let object: AudioObjectID
    private let selector: AudioObjectPropertySelector
    private let token: Int

    init(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, onChange: @escaping @Sendable () -> Void) {
        self.object = object
        self.selector = selector
        token = Self.registry.withLock {
            $0.last += 1
            $0.handlers[$0.last] = onChange
            return $0.last
        }
        var address = SoundWatch.address(selector)
        AudioObjectAddPropertyListener(object, &address, propertyChanged, UnsafeMutableRawPointer(bitPattern: token))
    }

    deinit {
        var address = SoundWatch.address(selector)
        AudioObjectRemovePropertyListener(object, &address, propertyChanged, UnsafeMutableRawPointer(bitPattern: token))
        Self.registry.withLock { $0.handlers[token] = nil }
    }

    static func call(_ token: Int) { registry.withLock { $0.handlers[token] }?() }
}

private func propertyChanged(
    _: AudioObjectID, _: UInt32, _: UnsafePointer<AudioObjectPropertyAddress>, _ client: UnsafeMutableRawPointer?
) -> OSStatus {
    PropertyListener.call(Int(bitPattern: client))
    return noErr
}
#endif
