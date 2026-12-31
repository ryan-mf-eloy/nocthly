import Foundation

/// A subject kept apart from the others: its meetings, notes and conversations, and what the assistant may see about it.
public struct Project: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// An SF Symbol, or one emoji.
    public var symbol: String
    /// "#RRGGBB"
    public var colorHex: String
    /// What the assistant should know, in the person's words: who the client is, acronyms, what matters.
    public var context: String
    /// The connections the assistant may use here. `nil` is all of them, also those added later.
    public var connections: [UUID]?
    public var isArchived: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(), name: String, symbol: String = Project.symbols[0], colorHex: String = Project.colors[0], context: String = "",
        connections: [UUID]? = nil, isArchived: Bool = false, createdAt: Date = Date(), updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.colorHex = colorHex
        self.context = context
        self.connections = connections
        self.isArchived = isArchived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public static let colors = ["#B7B3F5", "#9CC7F2", "#9AD8C1", "#C5DE8E", "#F4D08B", "#F5B8A0", "#F2A8C5", "#D8B4F0"]
    public static let symbols = [
        "folder", "briefcase", "building.2", "cart", "paintbrush", "hammer", "chart.bar", "graduationcap", "heart", "airplane", "house", "star",
    ]

    /// A new one with a colour nobody uses yet, while there are any.
    public static func new(named name: String, besides others: [Project]) -> Project {
        let used = Set(others.map(\.colorHex))
        let color = colors.first { !used.contains($0) } ?? colors[others.count % colors.count]
        return Project(name: name.trimmingCharacters(in: .whitespacesAndNewlines), colorHex: color)
    }
}

/// What a project can hold.
public enum ProjectItemID: Hashable, Sendable {
    case meeting(UUID)
    case note(UUID)
    case conversation(UUID)
}

/// One line of the page of a project.
public struct ProjectItem: Hashable, Identifiable, Sendable {
    public var id: ProjectItemID
    public var title: String
    /// When the meeting happened, or when the note or the conversation last changed.
    public var date: Date
    public init(id: ProjectItemID, title: String, date: Date) {
        self.id = id
        self.title = title
        self.date = date
    }
}

public protocol ProjectsRepository: Sendable {
    /// Every project, archived ones last, by name.
    func projects() async throws -> [Project]
    func project(id: UUID) async throws -> Project?
    func save(_ project: Project) async throws
    /// What was in it stays, without a project.
    func delete(id: UUID) async throws
    /// Most recent first.
    func items(in projectID: UUID, limit: Int) async throws -> [ProjectItem]
    /// A conversation that moves forgets the session of its command-line agent, which remembers what it could see before.
    /// - Parameter projectID: `nil` takes it out of the one it is in.
    func assign(_ item: ProjectItemID, to projectID: UUID?) async throws
    /// Like `assign`, for a move that can be undone.
    /// - Returns: everything that went, for `putBack`. The note of a meeting goes with it.
    func move(_ item: ProjectItemID, to projectID: UUID?) async throws -> [ProjectItemID]
    /// Undoes a move: takes back what it took, and nothing else.
    /// - Parameter current: where the move left them. What was put in a third place since then stays there.
    func putBack(_ items: [ProjectItemID], in projectID: UUID?, from current: UUID?) async throws
    func changes() -> AsyncStream<Void>
}

extension ProjectsRepository {
    public func move(_ item: ProjectItemID, to projectID: UUID?) async throws -> [ProjectItemID] {
        try await assign(item, to: projectID)
        return [item]
    }

    public func putBack(_ items: [ProjectItemID], in projectID: UUID?, from current: UUID?) async throws {
        for item in items { try await assign(item, to: projectID) }
    }
}
