import Foundation
import NocthlyCore

/// A way to know what plays, and to control it.
protocol MediaSource: Sendable {
    /// Reports what plays and every change. Returns when this way does not work, or after the task was cancelled and
    /// nothing of it runs any more.
    func follow(_ report: @escaping @Sendable (NowPlaying?) async -> Void) async
    /// `false` when it was refused.
    /// - Parameters:
    ///   - command: Never `toggle` or `skip`: see `PlayingState.expect`.
    ///   - app: The one that plays, or that played last.
    func perform(_ command: MediaCommand, in app: String) async -> Bool
}
