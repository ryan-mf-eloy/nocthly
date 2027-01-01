import Foundation

/// How much of the agenda is looked at at once.
public enum AgendaView: String, Codable, CaseIterable, Sendable {
    /// The next things, and the meetings of before.
    case upcoming, day, week, month
}
