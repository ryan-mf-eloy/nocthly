import Foundation
import NocthlyCore

/// What goes on around the clipboard.
enum WorldEvent: Hashable, Sendable {
    /// Why nobody can be copying anything.
    enum Absence: Hashable, Sendable { case screenOff, locked, asleep, otherUser }

    /// `nil` for a program without an identifier.
    case activated(Clip.Source?)
    case away(Absence)
    case back(Absence)
}

/// What the watcher asks of the Mac besides the clipboard.
@MainActor
protocol ClipboardWorld: AnyObject {
    var frontApp: Clip.Source? { get }
    /// A password field has the keyboard, in any app.
    var isSecureInputOn: Bool { get }
    /// Seconds since somebody last touched the Mac.
    var idleTime: TimeInterval { get }
    func events() -> AsyncStream<WorldEvent>
    func openPrivacySettings()
}

/// The clock and the waiting, replaced in the tests.
struct WatchTime: Sendable {
    var now: @Sendable () -> Date
    var sleep: @Sendable (_ seconds: TimeInterval, _ tolerance: TimeInterval) async throws -> Void

    static let system = WatchTime(
        now: { Date() }, sleep: { try await Task.sleep(for: .seconds($0), tolerance: .seconds($1)) }
    )
}
