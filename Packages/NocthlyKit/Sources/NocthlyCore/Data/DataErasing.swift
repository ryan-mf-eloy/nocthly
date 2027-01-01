/// What "erase data" in the privacy settings can remove.
public enum DataScope: String, CaseIterable, Sendable {
    case conversations, meetings, notes, clips
    /// What the assistant knows: glossary, memory and knowledge.
    case personal
    case everything
}

/// How many items each scope holds, for the confirmation text.
public struct StoredDataCount: Hashable, Sendable {
    public var conversations: Int
    public var meetings: Int
    public var notes: Int
    /// Entries of the capture history. The files in the user's folder are never erased.
    public var captures: Int
    public var connections: Int
    /// What was copied, pinned ones included.
    public var clips: Int
    public var projects: Int
    public var terms: Int
    public var memories: Int
    /// Files, folders and texts the assistant looks things up in. The files themselves are never erased.
    public var knowledge: Int
    public var skills: Int

    public init(
        conversations: Int = 0, meetings: Int = 0, notes: Int = 0, captures: Int = 0, connections: Int = 0, clips: Int = 0, projects: Int = 0,
        terms: Int = 0, memories: Int = 0, knowledge: Int = 0, skills: Int = 0
    ) {
        self.conversations = conversations
        self.meetings = meetings
        self.notes = notes
        self.captures = captures
        self.connections = connections
        self.clips = clips
        self.projects = projects
        self.terms = terms
        self.memories = memories
        self.knowledge = knowledge
        self.skills = skills
    }

    public subscript(scope: DataScope) -> Int {
        switch scope {
        case .conversations: conversations
        case .meetings: meetings
        case .notes: notes
        case .clips: clips
        case .personal: terms + memories + knowledge + skills
        case .everything: conversations + meetings + notes + captures + connections + clips + projects + terms + memories + knowledge + skills
        }
    }
}

public protocol DataErasing: Sendable {
    func count() async throws -> StoredDataCount
    /// Cannot be undone. Stop a running meeting first.
    func erase(_ scope: DataScope) async throws
}
