import Foundation
import NocthlyCore
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// Where a name leads, asked before anything is sent there: a public name can point inside this network, at the router, the
/// printer or this Mac.
///
/// The name is looked up again by the request, and whoever owns it can answer something else then. That opens nothing: the
/// request is only sent after the place has shown a certificate for the name, and what is inside this network has none.
enum HostLookup {
    enum Failure: Error { case unknown, notPublic }

    /// Throws unless every address of the name is on the internet: which one is used is not decided here.
    static func check(_ host: String) async throws {
        let addresses = try await addresses(of: host)
        guard !addresses.isEmpty else { throw Failure.unknown }
        guard addresses.allSatisfy(\.isPublic) else { throw Failure.notPublic }
    }

    /// The system waits for as long as it likes, and cannot be told to stop. Whoever asked does not have to wait for it.
    private static func addresses(of host: String) async throws -> [NetworkAddress] {
        let waiting = MutexBox<CheckedContinuation<[NetworkAddress], any Error>?>(nil)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiting.withLock { $0 = continuation }
                if Task.isCancelled { waiting.take()?.resume(throwing: CancellationError()) }
                DispatchQueue.global(qos: .userInitiated).async {
                    // With the dot at its end it is not looked for inside the domains of this network.
                    let found = ask(host + ".")
                    waiting.take()?.resume(returning: found)
                }
            }
        } onCancel: {
            waiting.take()?.resume(throwing: CancellationError())
        }
    }

    private static func ask(_ name: String) -> [NetworkAddress] {
        var hints = addrinfo(), list: UnsafeMutablePointer<addrinfo>?
        hints.ai_family = AF_UNSPEC
        #if canImport(Glibc)
        hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
        #else
        hints.ai_socktype = SOCK_STREAM
        #endif
        guard getaddrinfo(name, nil, &hints, &list) == 0, let list else { return [] }
        defer { freeaddrinfo(list) }
        return sequence(first: list) { $0.pointee.ai_next }.map { NetworkAddress($0.pointee) }
    }
}

private extension MutexBox {
    func take<Wrapped: Sendable>() -> Wrapped? where Value == Wrapped? {
        withLock { value in
            defer { value = nil }
            return value
        }
    }
}

/// The number of a machine. What is not understood is not public.
struct NetworkAddress: Hashable, Sendable {
    /// 4 or 16 of them.
    let bytes: [UInt8]

    init(bytes: [UInt8]) { self.bytes = bytes }

    fileprivate init(_ info: addrinfo) {
        bytes = switch (info.ai_family, info.ai_addr) {
        case (AF_INET, let address?): address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { withUnsafeBytes(of: $0.pointee.sin_addr) { Array($0) } }
        case (AF_INET6, let address?): address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { withUnsafeBytes(of: $0.pointee.sin6_addr) { Array($0) } }
        default: []
        }
    }

    /// Anywhere on the internet, by the registries of the IANA of what is not:
    /// https://www.iana.org/assignments/iana-ipv4-special-registry and https://www.iana.org/assignments/iana-ipv6-special-registry
    var isPublic: Bool {
        switch bytes.count {
        case 4: return !Self.reserved4.contains { isInside($0.0, $0.1) }
        case 16:
            // An address of the old kind inside one of the new, for networks that only have the new ones.
            if isInside(Self.translated, 96) { return NetworkAddress(bytes: Array(bytes[12...])).isPublic }
            // Only this part was given out so far.
            return isInside([0x20], 3) && !Self.reserved6.contains { isInside($0.0, $0.1) }
        default: return false
        }
    }

    private func isInside(_ block: [UInt8], _ length: Int) -> Bool {
        (0..<length).allSatisfy { bit in
            let mask = UInt8(0x80) >> UInt8(bit % 8)
            return bytes[bit / 8] & mask == (bit / 8 < block.count ? block[bit / 8] : 0) & mask
        }
    }

    private static let translated: [UInt8] = [0x00, 0x64, 0xFF, 0x9B]

    private static let reserved4: [([UInt8], Int)] = [
        ([0], 8), ([10], 8), ([100, 64], 10), ([127], 8), ([169, 254], 16), ([172, 16], 12), ([192, 0, 0], 24), ([192, 0, 2], 24), ([192, 31, 196], 24),
        ([192, 52, 193], 24), ([192, 88, 99], 24), ([192, 168], 16), ([192, 175, 48], 24), ([198, 18], 15), ([198, 51, 100], 24), ([203, 0, 113], 24),
        // To many at once, and what was never given out.
        ([224], 4), ([240], 4),
    ]

    private static let reserved6: [([UInt8], Int)] = [
        // Teredo, which has an address of the old kind in it, tests and protocols.
        ([0x20, 0x01, 0x00], 23), ([0x20, 0x01, 0x0D, 0xB8], 32), ([0x3F, 0xFF], 20),
        // 6to4, the same.
        ([0x20, 0x02], 16), ([0x26, 0x20, 0x00, 0x4F, 0x80, 0x00], 48),
    ]
}
