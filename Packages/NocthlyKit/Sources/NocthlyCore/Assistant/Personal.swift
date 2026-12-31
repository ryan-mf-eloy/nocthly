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

/// What the assistant did to the memories. It goes in the result of the tool, so that the conversation can show it and take it back.
public struct MemoryChange: Codable, Hashable, Sendable {
    /// `nil` for a new one.
    public var before: Memory?
    /// `nil` for one that was forgotten.
    public var after: Memory?

    public init(before: Memory? = nil, after: Memory? = nil) {
        self.before = before
        self.after = after
    }

    /// `nil` for the result of anything else.
    public init?(_ result: ToolResult) {
        guard !result.isError, let change = try? result.structured?["memoryChange"]?.decode(MemoryChange.self) else { return nil }
        self = change
    }

    public var structured: JSONValue? { (try? JSONValue(encoding: self)).map { ["memoryChange": $0] } }

    /// What became of it, for the line that offers to take it back.
    public enum State: Hashable, Sendable {
        case stands, undone
        /// The person changed it by hand since, and that is worth more.
        case changed
    }

    public func state(among memories: [Memory]) -> State {
        let id = (after ?? before)?.id, current = memories.first { $0.id == id }?.text
        if current == after?.text { return .stands }
        return current == before?.text || current == nil ? .undone : .changed
    }

    /// Leaves the memories as they were.
    public func undo(in memories: any MemoryRepository) async throws {
        if let before { return try await memories.save(before) }
        if let after { try await memories.delete(id: after.id) }
    }
}

/// Something the assistant can look things up in, chosen by the person.
public struct KnowledgeSource: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case file, folder, text }

    public enum State: Codable, Hashable, Sendable {
        case waiting
        case reading(done: Int, total: Int)
        case ready
        /// What was read of it before is still there to be searched.
        case failed(Problem)
    }

    /// Why nothing new could be read. Kept as what happened, so that it is said in the language of the moment.
    public enum Problem: String, Codable, CaseIterable, Error, Sendable {
        /// It was moved, deleted, or its drive is not here.
        case missing
        case notAllowed
        /// The drive it is in did not answer.
        case notResponding
        /// Nothing here opens this kind of file.
        case unsupported
        /// It has a password.
        case locked
        case tooLarge
        /// There is no text in it.
        case empty
        case unreadable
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
    /// Documents of a folder that could not be read, or were too many.
    public var skippedCount: Int
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(), kind: Kind, title: String, url: URL? = nil, projectID: UUID? = nil, state: State = .waiting, fileCount: Int = 0,
        skippedCount: Int = 0, createdAt: Date = Date(), updatedAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.url = url
        self.projectID = projectID
        self.state = state
        self.fileCount = fileCount
        self.skippedCount = skippedCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// A stretch of a source that has what was looked for.
public struct KnowledgePassage: Hashable, Sendable {
    public var sourceID: UUID
    public var sourceTitle: String
    /// Inside the source: the file of a folder, the heading it is under.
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
    /// Starts reading it, and tells how it goes through `changes`. Throws a `KnowledgeSource.Problem` when there is nothing to
    /// read there. One that is already there is only read again.
    func add(_ url: URL, projectID: UUID?) async throws
    /// A text written or pasted by the person. Saving it again replaces it.
    func save(text: String, titled title: String, id: UUID?, projectID: UUID?) async throws
    /// Of a source of the kind `.text`.
    func text(of id: UUID) async throws -> String?
    func delete(id: UUID) async throws
    /// Reads what changed on the disk, and goes on with what was left in the middle. Returns when there is nothing left to read.
    func refresh() async
    /// Reads all of a source again, also what did not change.
    func readAgain(id: UUID) async throws
    /// The best first. Those with every word of `query` come before those with only some.
    func search(_ query: String, in projectID: UUID?, limit: Int) async throws -> [KnowledgePassage]
    func changes() -> AsyncStream<Void>
}

extension KnowledgeSource.Problem: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .missing: L("Não está mais onde estava.", "It is no longer where it was.")
        case .notAllowed: L("O Mac não deixou abrir.", "The Mac did not allow opening it.")
        case .notResponding: L("O drive não respondeu a tempo.", "The drive did not answer in time.")
        case .unsupported: L("O Nocthly não lê este tipo de arquivo.", "Nocthly cannot read this kind of file.")
        case .locked: L("Está protegido por senha.", "It is protected by a password.")
        case .tooLarge: L("É grande demais para ler.", "It is too large to read.")
        case .empty: L("Não há texto nele.", "There is no text in it.")
        case .unreadable: L("Não deu para ler.", "It could not be read.")
        }
    }
}
