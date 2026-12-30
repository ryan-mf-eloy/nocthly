import Foundation

struct OutputRoute: Hashable, Sendable {
    var device: UInt32
    var sampleRate: Double
    var isBluetooth: Bool
}

/// Waits for the output to stop changing after the microphone opened.
///
/// Opening a headset's microphone takes it from its music profile to its call profile. A tap started right before
/// that change delivers nothing for the rest of the recording and reports no error.
struct RouteSettle: Sendable {
    static let limit: TimeInterval = 3

    private var startedAt: TimeInterval?
    private var route: OutputRoute?
    private var changedAt: TimeInterval = 0

    /// - Returns: `true` when the tap can be built.
    mutating func observe(_ route: OutputRoute?, at time: TimeInterval) -> Bool {
        guard let startedAt else {
            startedAt = time
            self.route = route
            changedAt = time
            return false
        }
        if route != self.route {
            self.route = route
            changedAt = time
        }
        if time - startedAt >= Self.limit { return true }
        guard let route else { return false }
        // A headset still at a music rate may be about to change; at a call rate it already did.
        let quiet = route.isBluetooth && route.sampleRate >= 44_100 ? 2 : 0.2
        return time - changedAt >= quiet
    }
}
