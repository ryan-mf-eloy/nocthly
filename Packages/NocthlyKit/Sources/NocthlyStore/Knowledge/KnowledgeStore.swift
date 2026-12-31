import Foundation
import GRDB
import NocthlyCore

/// What the assistant can look things up in. Only the text is kept, in passages; the files stay where they are.
///
/// Nothing watches the disk. It is looked at when the assistant opens and when it searches, a file at a time, each one saved before the
/// next, so that quitting in the middle loses nothing.
public actor KnowledgeStore: KnowledgeService {
    private let database: NocthlyDatabase
    private let files: (any FileReading)?
    private let limits: KnowledgeLimits
    private let patience: Duration
    private let now: @Sendable () -> Date
    private var reading: Task<Void, Never>?
    private var isAskedAgain = false
    private var lastLook: Date?
    /// Something that was read is gone, and the index still has its words.
    private var hasLeftovers = false
    private let ends = ChangeBroadcaster<Void>()

    /// Searches in a row, as in one answer, look at the disk once.
    private static let freshness: TimeInterval = 60
    private static let documents: Set<FileAttachment.Kind> = [.document, .sheet, .slides, .text]

    /// - Parameter files: without it only the texts of the person are taken.
    public init(database: NocthlyDatabase, files: (any FileReading)?) {
        self.init(database: database, files: files, limits: KnowledgeLimits())
    }

    /// - Parameter patience: how long a search waits for what changed to be read. After that it answers with what there is.
    init(
        database: NocthlyDatabase, files: (any FileReading)?, limits: KnowledgeLimits, patience: Duration = .milliseconds(1_500),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.database = database
        self.files = files
        self.limits = limits
        self.patience = patience
        self.now = now
    }

    // MARK: Sources

    public nonisolated func changes() -> AsyncStream<Void> { database.changes(in: .knowledge) }

    public func sources(in projectID: UUID?) async throws -> [KnowledgeSource] {
        try await database.read { db in
            try Row.fetchAll(db, sql: """
                SELECT *, (SELECT count(*) FROM knowledge_file WHERE sourceID = knowledge.id AND problem IS NULL) AS fileCount
                FROM knowledge WHERE \(ProjectStore.scope) ORDER BY pk DESC
                """, arguments: [projectID]).map(KnowledgeSource.init(row:))
        }
    }

    public func add(_ url: URL, projectID: UUID?) async throws {
        let place: (url: URL, isFolder: Bool)
        do {
            place = try await FolderAccess.run(in: url.deletingLastPathComponent(), within: FolderAccess.questionLimit) {
                let real = url.resolvingSymlinksInPath().standardizedFileURL
                guard FileManager.default.fileExists(atPath: real.path) else { throw KnowledgeSource.Problem.missing }
                return (real, FolderAccess.isFolder(real))
            }
            if !place.isFolder {
                guard let files else { throw KnowledgeSource.Problem.unsupported }
                _ = try await files.describe(place.url)
            }
        } catch {
            throw KnowledgeSource.Problem(error)
        }
        let source = KnowledgeSource(kind: place.isFolder ? .folder : .file, title: place.url.lastPathComponent, url: place.url, projectID: projectID)
        try await database.write([.knowledge]) { db in
            try ProjectStore.check(projectID, db)
            if let id = try UUID.fetchOne(db, sql: "SELECT id FROM knowledge WHERE url = ? AND projectID IS ?", arguments: [place.url.absoluteString, projectID]) {
                return try Self.forgetDates(of: id, db)
            }
            try source.insert(text: nil, db)
        }
        begin()
    }

    public func save(text: String, titled title: String, id: UUID?, projectID: UUID?) async throws {
        let passages = PassageSplitter.passages(of: String(text.prefix(limits.charactersPerFile))), date = now()
        let title = title.isEmpty ? String(text.drop(while: \.isWhitespace).prefix { !$0.isNewline }.prefix(60)) : title
        let wasThere = try await database.write([.knowledge]) { db in
            try ProjectStore.check(projectID, db)
            var source = KnowledgeSource(kind: .text, title: title, projectID: projectID, state: .ready, createdAt: date, updatedAt: date)
            source.id = id ?? source.id
            let old = try Row.fetchOne(db, sql: "SELECT createdAt FROM knowledge WHERE id = ?", arguments: [source.id])
            if let old {
                source.createdAt = Date(stored: old["createdAt"])
                try db.execute(sql: "DELETE FROM knowledge_file WHERE sourceID = ?", arguments: [source.id])
                try db.execute(
                    sql: "UPDATE knowledge SET title = ?, text = ?, projectID = ?, updatedAt = ? WHERE id = ?",
                    arguments: [title, text, projectID, date.stored, source.id]
                )
            } else {
                try source.insert(text: text, db)
            }
            try Self.insert(passages, of: KnowledgeFile(url: URL(filePath: "/"), path: "", byteCount: text.utf8.count), in: source, db)
            return old != nil
        }
        if wasThere { await database.forgetWords(in: "passage_search") }
    }

    public func text(of id: UUID) async throws -> String? {
        try await database.read { try String.fetchOne($0, sql: "SELECT text FROM knowledge WHERE id = ?", arguments: [id]) }
    }

    public func delete(id: UUID) async throws {
        try await database.write([.knowledge]) { try $0.execute(sql: "DELETE FROM knowledge WHERE id = ?", arguments: [id]) }
        await database.forgetWords(in: "passage_search")
    }

    // MARK: Reading

    public func refresh() async { await begin().value }

    public func readAgain(id: UUID) async throws {
        try await database.write([.knowledge]) { try Self.forgetDates(of: id, $0) }
        begin()
    }

    /// What was read stays until it is read again.
    private static func forgetDates(of id: UUID, _ db: Database) throws {
        try db.execute(sql: "UPDATE knowledge_file SET modifiedAt = NULL, byteCount = -1 WHERE sourceID = ?", arguments: [id])
        try db.execute(
            sql: "UPDATE knowledge SET state = ? WHERE id = ? AND kind <> ?",
            arguments: [try JSONColumn.encode(KnowledgeSource.State.waiting), id, KnowledgeSource.Kind.text.rawValue]
        )
    }

    @discardableResult
    private func begin() -> Task<Void, Never> {
        isAskedAgain = true
        if let reading { return reading }
        let task = Task(priority: .utility) { await readAll() }
        reading = task
        return task
    }

    private func readAll() async {
        while isAskedAgain {
            isAskedAgain = false
            let sources = ((try? await sources(in: nil)) ?? []).filter { $0.kind != .text }
            // What was just added is what the person is looking at.
            for source in sources.filter({ $0.state == .waiting }) + sources.filter({ $0.state != .waiting }) { await read(source) }
            // It takes a while with much knowledge, and something can be added meanwhile.
            if hasLeftovers, !isAskedAgain {
                hasLeftovers = false
                await database.forgetWords(in: "passage_search")
            }
        }
        lastLook = now()
        reading = nil
        ends.send(())
    }

    private func read(_ source: KnowledgeSource) async {
        guard let url = source.url else { return }
        let contents: KnowledgeFolder.Contents, known: [String: KnownFile]
        do {
            contents = try await FolderAccess.run(in: url, within: .seconds(60)) { [limits] in
                if source.kind == .folder { return try KnowledgeFolder.contents(of: url, limits: limits) }
                return KnowledgeFolder.Contents(files: [try KnowledgeFolder.file(at: url)])
            }
            known = try await knownFiles(of: source.id)
        } catch {
            // What was read before is still true enough to answer with.
            return await set(.failed(KnowledgeSource.Problem(error)), of: source)
        }
        let paths = Set(contents.files.map(\.path)), gone = known.values.filter { !paths.contains($0.path) }.map(\.key)
        if !gone.isEmpty {
            hasLeftovers = true
            _ = try? await database.write([.knowledge]) { db in
                for key in gone { try db.execute(sql: "DELETE FROM knowledge_file WHERE pk = ?", arguments: [key]) }
            }
        }
        let changed = contents.files.filter { file in
            guard let old = known[file.path] else { return true }
            return old.modifiedAt != file.modifiedAt?.stored || old.byteCount != file.byteCount
        }
        let total = contents.files.count
        if !changed.isEmpty { await set(.reading(done: total - changed.count, total: total), of: source) }
        for (index, file) in changed.enumerated() {
            // The new passages take the place of those the file had.
            let room = limits.passages - ((try? await passageCount(of: source.id, without: known[file.path]?.key)) ?? 0)
            var (passages, problem) = await passages(of: file, in: source)
            if problem == nil, passages.count > room { (passages, problem) = ([], .tooLarge) }
            if known[file.path] != nil { hasLeftovers = true }
            let progress = KnowledgeSource.State.reading(done: total - changed.count + index + 1, total: total)
            // Removed by the person meanwhile, or the disk is full: the rest would have the same end.
            guard await save(passages, problem: problem, of: file, in: source, progress: progress) else { return }
        }
        await finish(source, skipped: contents.skipped)
    }

    private func passages(of file: KnowledgeFile, in source: KnowledgeSource) async -> ([PassageSplitter.Passage], KnowledgeSource.Problem?) {
        guard let files else { return ([], .unsupported) }
        do {
            // In a folder there are pictures and recordings that nobody meant. A file was chosen by itself.
            if source.kind == .folder {
                guard Self.documents.contains(try await files.describe(file.url).kind) else { return ([], .unsupported) }
            }
            let passages = PassageSplitter.passages(of: String(try await text(of: file.url, with: files).prefix(limits.charactersPerFile)))
            return (passages, passages.isEmpty ? .empty : nil)
        } catch {
            return ([], KnowledgeSource.Problem(error))
        }
    }

    /// One file that never answers, in a drive that stopped for example, does not hold the others.
    private func text(of url: URL, with files: any FileReading) async throws -> String {
        let (results, answer) = AsyncStream.makeStream(of: Result<String, any Error>.self)
        let work = Task {
            do { answer.yield(.success(try await files.read(url).text)) } catch { answer.yield(.failure(error)) }
        }
        let clock = Task { [fileLimit = limits.timePerFile] in
            try await Task.sleep(for: fileLimit)
            answer.yield(.failure(KnowledgeSource.Problem.notResponding))
        }
        defer {
            work.cancel()
            clock.cancel()
        }
        for await result in results { return try result.get() }
        throw CancellationError()
    }

    // MARK: Records

    private struct KnownFile: Sendable {
        var key: Int64
        var path: String
        var modifiedAt: Double?
        var byteCount: Int
    }

    private func knownFiles(of id: UUID) async throws -> [String: KnownFile] {
        try await database.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT pk, path, modifiedAt, byteCount FROM knowledge_file WHERE sourceID = ?", arguments: [id])
            return Dictionary(uniqueKeysWithValues: rows.map { row in
                (row["path"], KnownFile(key: row["pk"], path: row["path"], modifiedAt: row["modifiedAt"], byteCount: row["byteCount"]))
            })
        }
    }

    private func passageCount(of id: UUID, without file: Int64?) async throws -> Int {
        try await database.read { db in
            try Int.fetchOne(db, sql: """
                SELECT count(*) FROM passage WHERE fileID IN (SELECT pk FROM knowledge_file WHERE sourceID = ?1 AND pk IS NOT ?2)
                """, arguments: [id, file]) ?? 0
        }
    }

    /// - Returns: false when there is nowhere to put it.
    private func save(
        _ passages: [PassageSplitter.Passage], problem: KnowledgeSource.Problem?, of file: KnowledgeFile, in source: KnowledgeSource,
        progress: KnowledgeSource.State
    ) async -> Bool {
        var file = file
        // It may work the next time, although the file is the same.
        if problem == .notResponding || problem == .notAllowed || problem == .missing { (file.modifiedAt, file.byteCount) = (nil, -1) }
        let isSaved = try? await database.write([.knowledge]) { [file] db in
            guard try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM knowledge WHERE id = ?)", arguments: [source.id]) == true else { return false }
            try db.execute(sql: "DELETE FROM knowledge_file WHERE sourceID = ? AND path = ?", arguments: [source.id, file.path])
            try Self.insert(passages, of: file, problem: problem, in: source, db)
            try db.execute(sql: "UPDATE knowledge SET state = ? WHERE id = ?", arguments: [try JSONColumn.encode(progress), source.id])
            return true
        }
        return isSaved == true
    }

    private static func insert(
        _ passages: [PassageSplitter.Passage], of file: KnowledgeFile, problem: KnowledgeSource.Problem? = nil, in source: KnowledgeSource, _ db: Database
    ) throws {
        try db.execute(
            sql: "INSERT INTO knowledge_file (sourceID, path, modifiedAt, byteCount, problem) VALUES (?, ?, ?, ?, ?)",
            arguments: [source.id, file.path, file.modifiedAt?.stored, file.byteCount, problem?.rawValue]
        )
        let key = db.lastInsertedRowID
        let statement = try db.cachedStatement(sql: "INSERT INTO passage (fileID, place, text, subject) VALUES (?, ?, ?, ?)")
        for passage in passages {
            let subject = [source.title, file.path, passage.heading ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
            try statement.execute(arguments: [key, passage.heading, passage.text, subject])
        }
    }

    /// Writes only what is different, so that looking at what did not change costs nothing and moves nothing on screen.
    private func set(_ state: KnowledgeSource.State, of source: KnowledgeSource) async {
        _ = try? await database.write([.knowledge]) { db in
            let state = try JSONColumn.encode(state)
            try db.execute(sql: "UPDATE knowledge SET state = ? WHERE id = ? AND state <> ?", arguments: [state, source.id, state])
        }
    }

    private func finish(_ source: KnowledgeSource, skipped: Int) async {
        let date = now()
        _ = try? await database.write([.knowledge]) { db in
            let problems = try Row.fetchAll(
                db, sql: "SELECT problem, count(*) AS count FROM knowledge_file WHERE sourceID = ? GROUP BY problem", arguments: [source.id]
            ).map { (problem: ($0["problem"] as String?).flatMap(KnowledgeSource.Problem.init(rawValue:)), count: $0["count"] as Int) }
            let read = problems.filter { $0.problem == nil }.reduce(0) { $0 + $1.count }
            // Not a document: nothing is missing without it.
            let failed = problems.filter { $0.problem != nil && $0.problem != .unsupported }.reduce(0) { $0 + $1.count }
            let state: KnowledgeSource.State = switch source.kind {
            case .folder: read > 0 ? .ready : .failed(failed + skipped > 0 ? .unreadable : .empty)
            default: problems.first?.problem.map { .failed($0) } ?? .ready
            }
            let text = try JSONColumn.encode(state), count = source.kind == .folder ? failed + skipped : 0
            try db.execute(
                sql: "UPDATE knowledge SET state = ?, skippedCount = ?, updatedAt = ? WHERE id = ? AND (state <> ? OR skippedCount <> ?)",
                arguments: [text, count, date.stored, source.id, text, count]
            )
        }
    }

    // MARK: Searching

    public func search(_ query: String, in projectID: UUID?, limit: Int) async throws -> [KnowledgePassage] {
        let query = SearchQuery(query)
        guard let pattern = query.pattern, limit > 0 else { return [] }
        if reading != nil || lastLook.map({ now().timeIntervalSince($0) > Self.freshness }) ?? true { await look() }
        return try await database.read { db in
            var hits = try Self.hits(for: pattern, in: projectID, limit: limit, db)
            if hits.count < limit, let loose = query.loosePattern {
                let found = Set(hits.map(\.key))
                hits += try Self.hits(for: loose, in: projectID, limit: limit, db).filter { !found.contains($0.key) }
            }
            return hits.prefix(limit).map(\.passage)
        }
    }

    private static func hits(for pattern: String, in projectID: UUID?, limit: Int, _ db: Database) throws -> [(key: Int64, passage: KnowledgePassage)] {
        try Row.fetchAll(db, sql: """
            SELECT passage.pk, passage.text, passage.place, knowledge_file.path, knowledge.id, knowledge.title
            FROM passage_search
            JOIN passage ON passage.pk = passage_search.rowid
            JOIN knowledge_file ON knowledge_file.pk = passage.fileID
            JOIN knowledge ON knowledge.id = knowledge_file.sourceID
            WHERE passage_search MATCH ?2 AND \(ProjectStore.scope)
            ORDER BY bm25(passage_search, 1.0, 0.7), passage.pk LIMIT ?3
            """, arguments: [projectID, pattern, limit]).map { row in
                let place = [row["path"] as String, row["place"] as String? ?? ""].filter { !$0.isEmpty }.joined(separator: " › ")
                return (row["pk"], KnowledgePassage(sourceID: row["id"], sourceTitle: row["title"], place: place.isEmpty ? nil : place, text: row["text"]))
            }
    }

    /// Waits a moment for what changed. A folder that was just added can take minutes, and the answer does not.
    private func look() async {
        let ended = ends.stream()
        begin()
        await withTaskGroup(of: Void.self) { [patience] group in
            group.addTask { for await _ in ended { return } }
            group.addTask { try? await Task.sleep(for: patience) }
            await group.next()
            group.cancelAll()
        }
    }
}

private extension KnowledgeSource {
    init(row: Row) throws {
        self.init(
            id: row["id"], kind: Kind(rawValue: row["kind"]) ?? .file, title: row["title"], url: (row["url"] as String?).flatMap(URL.init(string:)),
            projectID: row["projectID"], state: try JSONColumn.decode(from: row["state"]), fileCount: row["fileCount"], skippedCount: row["skippedCount"],
            createdAt: Date(stored: row["createdAt"]), updatedAt: Date(stored: row["updatedAt"])
        )
    }

    func insert(text: String?, _ db: Database) throws {
        try db.execute(sql: """
            INSERT INTO knowledge (id, kind, title, url, text, projectID, state, skippedCount, createdAt, updatedAt) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """, arguments: [
                id, kind.rawValue, title, url?.absoluteString, text, projectID, try JSONColumn.encode(state), skippedCount, createdAt.stored, updatedAt.stored,
            ])
    }
}
