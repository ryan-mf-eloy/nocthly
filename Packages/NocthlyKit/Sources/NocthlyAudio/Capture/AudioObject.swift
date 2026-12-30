import CoreAudio
import Foundation
import NocthlyCore

/// A Core Audio call that failed.
struct AudioHardwareError: Error, CustomStringConvertible {
    var operation: String
    var status: OSStatus

    var description: String { "\(operation) failed (\(status))" }

    static func check(_ status: OSStatus, _ operation: String) throws {
        guard status == noErr else { throw AudioHardwareError(operation: operation, status: status) }
    }
}

/// Typed access to the properties of a Core Audio object.
struct AudioObject: Hashable, Sendable {
    static let system = AudioObject(id: AudioObjectID(kAudioObjectSystemObject))

    var id: AudioObjectID

    static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
    }

    /// - Parameter value: holds the property's type; its content does not matter.
    func read<Value: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, _ value: Value) -> Value? {
        var address = Self.address(selector)
        var value = value
        var size = UInt32(MemoryLayout<Value>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0)
        }
        return status == noErr ? value : nil
    }

    func flag(_ selector: AudioObjectPropertySelector) -> Bool { read(selector, UInt32(0)) ?? 0 != 0 }

    func string(_ selector: AudioObjectPropertySelector) -> String? {
        var address = Self.address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0)
        }
        // The caller owns strings returned by Core Audio.
        guard status == noErr, let string = value?.takeRetainedValue() as String?, !string.isEmpty else { return nil }
        return string
    }

    func objects(_ selector: AudioObjectPropertySelector) -> [AudioObject] {
        var address = Self.address(selector)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](
            repeating: AudioObjectID(kAudioObjectUnknown), count: Int(size) / MemoryLayout<AudioObjectID>.size
        )
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &ids) == noErr else { return [] }
        // The list can shrink between the two calls.
        return ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).map(AudioObject.init(id:))
    }

    /// The default input or output device.
    func device(_ selector: AudioObjectPropertySelector) -> AudioObject? {
        guard let id = read(selector, AudioObjectID(kAudioObjectUnknown)), id != kAudioObjectUnknown else { return nil }
        return AudioObject(id: id)
    }

    var isAlive: Bool { flag(kAudioDevicePropertyDeviceIsAlive) }
    var sampleRate: Double { read(kAudioDevicePropertyNominalSampleRate, Float64(0)) ?? 0 }

    var isBluetooth: Bool {
        let transport = read(kAudioDevicePropertyTransportType, UInt32(0))
        return transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }
}

extension OutputRoute {
    static var current: OutputRoute? {
        AudioObject.system.device(kAudioHardwarePropertyDefaultOutputDevice).map {
            OutputRoute(device: $0.id, sampleRate: $0.sampleRate, isBluetooth: $0.isBluetooth)
        }
    }
}

/// Calls back when a property changes, for as long as it exists.
///
/// Uses the C functions because a listener block added from Swift cannot be removed: every bridging makes a new block,
/// and removing it reports success while the old one keeps being called. The C callback receives a number instead of a
/// pointer, because it can still run on Core Audio's thread while the listener goes away.
final class PropertyListener: Sendable {
    private struct Registry {
        var lastToken = 0
        var handlers: [Int: @Sendable () -> Void] = [:]
    }

    private static let registry = MutexBox(Registry())

    private let object: AudioObject
    private let selector: AudioObjectPropertySelector
    private let token: Int

    init(_ object: AudioObject, _ selector: AudioObjectPropertySelector, onChange: @escaping @Sendable () -> Void) {
        self.object = object
        self.selector = selector
        token = Self.registry.withLock {
            $0.lastToken += 1
            $0.handlers[$0.lastToken] = onChange
            return $0.lastToken
        }
        var address = AudioObject.address(selector)
        AudioObjectAddPropertyListener(object.id, &address, propertyChanged, UnsafeMutableRawPointer(bitPattern: token))
    }

    deinit {
        var address = AudioObject.address(selector)
        AudioObjectRemovePropertyListener(
            object.id, &address, propertyChanged, UnsafeMutableRawPointer(bitPattern: token)
        )
        Self.registry.withLock { $0.handlers[token] = nil }
    }

    fileprivate static func call(_ token: Int) {
        registry.withLock { $0.handlers[token] }?()
    }
}

private func propertyChanged(
    _: AudioObjectID, _: UInt32, _: UnsafePointer<AudioObjectPropertyAddress>, _ client: UnsafeMutableRawPointer?
) -> OSStatus {
    PropertyListener.call(Int(bitPattern: client))
    return noErr
}
