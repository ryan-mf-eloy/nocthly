import Foundation

/// A word of the person's world: what it means, and how it sounds when somebody says it.
public struct GlossaryTerm: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// As it is written, e.g. "OKR" or "Nocthly".
    public var term: String
    public var meaning: String
    /// What a transcription writes in its place, e.g. "oquei erre" or "noctly". The text of a meeting is corrected with it.
    public var sounds: [String]
    /// `nil` is everywhere.
    public var projectID: UUID?
    public var createdAt: Date

    public init(id: UUID = UUID(), term: String, meaning: String = "", sounds: [String] = [], projectID: UUID? = nil, createdAt: Date = Date()) {
        self.id = id
        self.term = term
        self.meaning = meaning
        self.sounds = sounds
        self.projectID = projectID
        self.createdAt = createdAt
    }
}

public protocol GlossaryRepository: Sendable {
    /// In alphabetical order.
    /// - Parameter projectID: those of the project and those of everywhere. `nil` is every one there is.
    func terms(in projectID: UUID?) async throws -> [GlossaryTerm]
    func save(_ term: GlossaryTerm) async throws
    func delete(id: UUID) async throws
    func changes() -> AsyncStream<Void>
}

/// Something about the person or their work that the assistant keeps for the next conversations. In their words, and theirs to change.
public struct Memory: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var text: String
    /// `nil` is everywhere.
    public var projectID: UUID?
    /// Where it was said.
    public var conversationID: UUID?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(), text: String, projectID: UUID? = nil, conversationID: UUID? = nil, createdAt: Date = Date(), updatedAt: Date = Date()
    ) {
        self.id = id
        self.text = text
        self.projectID = projectID
        self.conversationID = conversationID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public protocol MemoryRepository: Sendable {
    /// The last changed first.
    /// - Parameter projectID: those of the project and those of everywhere. `nil` is every one there is.
    func memories(in projectID: UUID?) async throws -> [Memory]
    func save(_ memory: Memory) async throws
    func delete(id: UUID) async throws
    func deleteAll() async throws
    func changes() -> AsyncStream<Void>
}

/// Something the assistant can look things up in, chosen by the person.
public struct KnowledgeSource: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case file, folder, text }

    public enum State: Codable, Hashable, Sendable {
        case waiting
        case reading(done: Int, total: Int)
        case ready
        /// It can be shown.
        case failed(message: String)
    }

    public var id: UUID
    public var kind: Kind
    public var title: String
    /// Where the file or the folder is. It stays there: only its text is kept, to be searched.
    public var url: URL?
    /// `nil` is everywhere.
    public var projectID: UUID?
    public var state: State
    /// Files read from it.
    public var fileCount: Int
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(), kind: Kind, title: String, url: URL? = nil, projectID: UUID? = nil, state: State = .waiting, fileCount: Int = 0,
        createdAt: Date = Date(), updatedAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.url = url
        self.projectID = projectID
        self.state = state
        self.fileCount = fileCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// A stretch of a source that has what was looked for.
public struct KnowledgePassage: Hashable, Sendable {
    public var sourceID: UUID
    public var sourceTitle: String
    /// Inside the source: the file of a folder, the page.
    public var place: String?
    public var text: String
    public init(sourceID: UUID, sourceTitle: String, place: String? = nil, text: String) {
        self.sourceID = sourceID
        self.sourceTitle = sourceTitle
        self.place = place
        self.text = text
    }
}

public protocol KnowledgeService: Sendable {
    /// - Parameter projectID: those of the project and those of everywhere. `nil` is every one there is.
    func sources(in projectID: UUID?) async throws -> [KnowledgeSource]
    /// Starts reading it, and tells how it goes through `changes`.
    func add(_ url: URL, projectID: UUID?) async throws
    /// A text written or pasted by the person. Saving it again replaces it.
    func save(text: String, titled title: String, id: UUID?, projectID: UUID?) async throws
    /// Of a source of the kind `.text`.
    func text(of id: UUID) async throws -> String?
    func delete(id: UUID) async throws
    /// Reads again what changed on the disk.
    func refresh() async
    func search(_ query: String, in projectID: UUID?, limit: Int) async throws -> [KnowledgePassage]
    func changes() -> AsyncStream<Void>
}
