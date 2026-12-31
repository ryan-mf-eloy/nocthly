import Foundation
import NocthlyCore

enum MediaOutcome: Hashable, Sendable {
    case done
    /// It was not sent, so another way may be tried.
    case refused
    /// No answer. It may have been done, and a second time would skip two songs.
    case unsure
}

/// A way to know what plays in every app, and to control it.
protocol MediaSource: Sendable {
    /// Reports what plays and every change. Returns when this way does not work, or after the task was cancelled and
    /// nothing of it runs any more.
    func follow(_ report: @escaping @Sendable (NowPlaying?) async -> Void) async
    /// - Parameters:
    ///   - command: Never `toggle` or `skip`: see `PlayingState.expect`.
    ///   - app: The one that plays, or that played last.
    func perform(_ command: MediaCommand, in app: String) async -> MediaOutcome
}
