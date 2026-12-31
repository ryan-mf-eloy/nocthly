import Foundation
import NocthlyCore

/// Whether this app may control another one.
enum AutomationPermission: Hashable, Sendable {
    case granted, denied
    /// The person was not asked yet.
    case undecided
    /// macOS did not say, for example because the other app just closed.
    case unknown
}

/// What the service needs from macOS, kept apart so that everything else can be tested without it.
struct MediaSystem: Sendable {
    var ownID: String?
    /// The name of an installed app, as the person sees it.
    var name: @Sendable (String) -> String?
    var isRunning: @Sendable (String) -> Bool
    /// Brings it to the front, and starts it first when it is closed.
    var open: @MainActor @Sendable (String) -> Void
    /// What the players announce and when they make a sound, for as long as the stream is read.
    var events: @Sendable () -> AsyncStream<PlayerEvent>
    /// - Parameter asks: Shows the question of macOS when it was never answered, and waits for the answer.
    var permission: @Sendable (_ id: String, _ asks: Bool) async -> AutomationPermission
    var run: @Sendable (_ script: String) async -> PlayerScript.Outcome
    var picture: @Sendable (URL) async -> Data?
}
