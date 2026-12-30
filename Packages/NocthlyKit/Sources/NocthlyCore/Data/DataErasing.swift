/// What "erase data" in the privacy settings can remove.
public enum DataScope: String, CaseIterable, Sendable {
    case conversations, meetings, notes, everything
}

/// How many items each scope holds, for the confirmation text.
public struct StoredDataCount: Hashable, Sendable {
    public var conversations: Int
    public var meetings: Int
    public var notes: Int
    /// Entries of the capture history. The files in the user's folder are never erased.
    public var captures: Int
    public var connections: Int

    public init(conversations: Int = 0, meetings: Int = 0, notes: Int = 0, captures: Int = 0, connections: Int = 0) {
        self.conversations = conversations
        self.meetings = meetings
        self.notes = notes
        self.captures = captures
        self.connections = connections
    }

    public subscript(scope: DataScope) -> Int {
        switch scope {
        case .conversations: conversations
        case .meetings: meetings
        case .notes: notes
        case .everything: conversations + meetings + notes + captures + connections
        }
    }
}

public protocol DataErasing: Sendable {
    func count() async throws -> StoredDataCount
    /// Cannot be undone. Stop a running meeting first.
    func erase(_ scope: DataScope) async throws
}
