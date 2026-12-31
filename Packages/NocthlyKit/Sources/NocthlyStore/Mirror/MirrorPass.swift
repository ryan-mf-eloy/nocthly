import Foundation
import GRDB
import NocthlyCore

/// One comparison of the folder with the notes.
///
/// For each note it compares three bodies: the note's, the file's and the one both sides had after the last sync.
/// Whichever side differs from the last one has changed. Nothing is overwritten or removed without checking that
/// it is still what was compared, so an edit made meanwhile waits for the next pass instead of being lost.
struct MirrorPass: Sendable {
    /// What is known about a Markdown file, to avoid reading it again while its date and size stay the same.
    struct SeenFile: Sendable {
        var modified: Date
        var size: UInt64
        /// `nil` for files that are not notes.
        var note: (id: UUID, fingerprint: Int64)?
    }

    private struct File: Sendable {
        /// Relative to the folder.
        var path: String
        var modified: Date
        var fingerprint: Int64
    }

    private struct NoteState: Sendable {
        var fingerprint: Int64
        var isBlank: Bool
    }

    private static let watchedFileLimit = 64

    let database: NocthlyDatabase
    let folder: URL
    private(set) var seenFiles: [String: SeenFile]
    private(set) var report = NotesMirror.Report()
    private var entries: [UUID: MirrorEntry] = [:]
    private var conflictCopies: [UUID] = []

    init(database: NocthlyDatabase, folder: URL, seenFiles: [String: SeenFile] = [:]) {
        self.database = database
        self.folder = folder
        self.seenFiles = seenFiles
    }

    mutating func run() async throws {
        let files = try scan()
        let folderPath = folder.path
        let (order, notes, stored) = try await database.read { db in
            var order: [UUID] = []
            var notes: [UUID: NoteState] = [:]
            let rows = try Row.fetchCursor(db, sql: "SELECT id, body FROM note ORDER BY createdAt, pk")
            while let row = try rows.next() {
                let id: UUID = row["id"], body: String = row["body"]
                order.append(id)
                notes[id] = NoteState(fingerprint: MirrorDocument.fingerprint(of: body), isBlank: body.allSatisfy(\.isWhitespace))
            }
            let stored = try Row.fetchAll(db, sql: "SELECT * FROM mirrored_note WHERE folder = ?", arguments: [folderPath]).map(MirrorEntry.init(row:))
            return (order, notes, stored)
        }
        entries = Dictionary(uniqueKeysWithValues: stored.map { ($0.noteID, $0) })
        let withoutNote = Set(entries.keys).union(files.keys).subtracting(order).sorted { $0.uuidString < $1.uuidString }
        for id in order + withoutNote {
            await attempt(id, path: entries[id]?.path ?? files[id]?.first?.path) { pass in
                try await pass.reconcile(id, note: notes[id], files: files[id] ?? [])
            }
        }
        for id in conflictCopies {
            await attempt(id, path: nil) { try await $0.createFile(for: id) }
        }
    }

    /// The folder, the folders that hold notes and the most recently edited files.
    var pathsToWatch: Set<String> {
        let recent = seenFiles.filter { $0.value.note != nil }.sorted { $0.value.modified > $1.value.modified }
            .prefix(Self.watchedFileLimit).map(\.key)
        let folders = entries.values.map { Self.directory(of: $0.path) }
        return Set((recent + folders).map { url(for: $0).path }).union([folder.path])
    }

    /// One bad file does not stop the others.
    private mutating func attempt(_ id: UUID, path: String?, _ body: (inout MirrorPass) async throws -> Void) async {
        do {
            try await body(&self)
        } catch {
            report.failures.append("\(path ?? id.uuidString): \(error.localizedDescription)")
        }
    }

    // MARK: Decisions

    private mutating func reconcile(_ id: UUID, note: NoteState?, files: [File]) async throws {
        let entry = entries[id]
        // A copied file has the same id. The known one counts and the others are left alone.
        let file = try files.first { $0.path == entry?.path } ?? files.first ?? overlookedFile(for: entry)

        if file == nil, let entry, isOnItsWay(entry.path) { return }

        switch (note, file) {
        case (nil, nil):
            try await forget(id)
        case (let note?, nil):
            if entry != nil || !note.isBlank { try await createFile(for: id) }
        case (nil, let file?):
            guard let entry, entry.fingerprint == file.fingerprint else { return try await importNote(id, from: file) }
            // Files of others stay, and so does the entry, or the note would come back.
            if entry.isOurs { try await removeFile(file, of: entry) }
        case (let note?, let file?) where note.fingerprint == file.fingerprint:
            if entry?.fingerprint != file.fingerprint || entry?.path != file.path {
                try await accept(file, for: id)
            }
        case (let note?, let file?):
            if let entry, entry.fingerprint == file.fingerprint {
                try await updateFile(file, of: id)
            } else if let entry, entry.fingerprint == note.fingerprint {
                try await updateNote(id, from: file)
            } else {
                try await resolveConflict(id, with: file)
            }
        }
    }

    /// Removes the app's own files that another folder has too.
    mutating func leave(for current: URL) async throws -> Int {
        let files = try scan()
        let (stored, there) = try await database.read { [folder] db in
            func entries(in folder: URL) throws -> [MirrorEntry] {
                try Row.fetchAll(db, sql: "SELECT * FROM mirrored_note WHERE folder = ?", arguments: [folder.path]).map(MirrorEntry.init(row:))
            }
            return (try entries(in: folder), Dictionary(uniqueKeysWithValues: try entries(in: current).map { ($0.noteID, $0) }))
        }
        entries = Dictionary(uniqueKeysWithValues: stored.map { ($0.noteID, $0) })
        for entry in stored where entry.isOurs {
            guard let copy = there[entry.noteID], copy.fingerprint == entry.fingerprint,
                  let file = files[entry.noteID]?.first(where: { $0.path == entry.path }), file.fingerprint == entry.fingerprint else { continue }
            await attempt(entry.noteID, path: entry.path) { pass in
                guard try pass.hand(file, over: current.appending(path: copy.path)) else { return }
                try await pass.removeFile(file, of: entry)
            }
        }
        return report.removed
    }

    /// What other apps keep in a file, such as tags, is nowhere else: the copy has to get it before the file goes.
    /// - Returns: false when the copy is not there, or has something of its own.
    private func hand(_ file: File, over copy: URL) throws -> Bool {
        guard let document = try load(file), let text = try? String(contentsOf: copy, encoding: .utf8), var new = MirrorDocument(parsing: text),
              new.id == document.id, MirrorDocument.fingerprint(of: new.body) == file.fingerprint else { return false }
        guard document.hasOtherFields, new.fields != document.fields else { return true }
        guard !new.hasOtherFields else { return false }
        new.takeFields(of: document)
        try Data(new.text.utf8).write(to: copy, options: .atomic)
        return true
    }

    // MARK: App to folder

    private mutating func createFile(for id: UUID) async throws {
        guard let note = try await fetchNote(id) else { return }
        let entry = entries[id]
        var directory = entry.map { Self.directory(of: $0.path) } ?? ""
        if !isDirectory(directory) { directory = "" }
        let baseName = MirrorFileName.base(for: note.body)
        let path = availablePath(for: baseName, in: directory)
        try createFile(MirrorDocument(id: id, body: note.body).text, at: path)
        report.written += 1
        try await save(MirrorEntry(
            noteID: id, path: path, baseName: baseName, fingerprint: MirrorDocument.fingerprint(of: note.body), isOurs: true,
            copies: syncImages(of: note.body, id: id, directory: directory, copies: entry?.copies ?? [])
        ))
    }

    private mutating func updateFile(_ file: File, of id: UUID) async throws {
        guard var document = try load(file), let note = try await fetchNote(id), try load(file) == document else { return }
        document.body = note.body
        try Data(document.text.utf8).write(to: url(for: file.path), options: .atomic)
        report.written += 1

        var entry = entries[id] ?? entryForForeignFile(file, id: id, body: document.body)
        entry.path = file.path
        entry.fingerprint = MirrorDocument.fingerprint(of: note.body)
        let directory = Self.directory(of: file.path)
        let baseName = MirrorFileName.base(for: note.body)
        if baseName != entry.baseName, MirrorFileName.isDerived(Self.name(of: file.path), from: entry.baseName) {
            let path = availablePath(for: baseName, in: directory, replacing: file.path)
            // The content is safe either way. A name that could not change is tried again on the next edit.
            if (try? move(file.path, to: path)) != nil {
                entry.path = path
                entry.baseName = baseName
            }
        }
        entry.copies = syncImages(of: note.body, id: id, directory: directory, copies: entry.copies)
        try await save(entry)
    }

    private mutating func removeFile(_ file: File, of entry: MirrorEntry) async throws {
        guard try load(file) != nil else { return }
        try FileManager.default.removeItemIfPresent(at: url(for: file.path))
        report.removed += 1
        try await forget(entry.noteID)
    }

    // MARK: Folder to app

    private mutating func updateNote(_ id: UUID, from file: File) async throws {
        guard let document = try load(file), var entry = entries[id] else { return }
        let known = entry.fingerprint
        entry.path = file.path
        entry.fingerprint = file.fingerprint
        entry.copies = syncImages(of: document.body, id: id, directory: Self.directory(of: file.path), copies: entry.copies)
        let isApplied = try await database.write([.notes]) { [entry, folderPath = folder.path] db in
            guard var note = try Note.fetch(id: id, from: db), MirrorDocument.fingerprint(of: note.body) == known else { return false }
            note.body = document.body
            note.updatedAt = max(note.updatedAt, file.modified)
            try note.save(to: db)
            try entry.save(to: db, folder: folderPath)
            return true
        }
        guard isApplied else { return }
        entries[id] = entry
        report.imported += 1
    }

    private mutating func importNote(_ id: UUID, from file: File) async throws {
        guard let document = try load(file) else { return }
        var entry = entryForForeignFile(file, id: id, body: document.body)
        if let known = entries[id] {
            entry.isOurs = known.isOurs
            entry.copies = known.copies
        }
        entry.copies = syncImages(of: document.body, id: id, directory: Self.directory(of: file.path), copies: entry.copies)
        let created = (try? FileManager.default.attributesOfItem(atPath: url(for: file.path).path))?[.creationDate] as? Date
        let note = Note(id: id, body: document.body, createdAt: min(created ?? file.modified, file.modified), updatedAt: file.modified)
        let isImported = try await database.write([.notes]) { [entry, folderPath = folder.path] db in
            guard try Note.fetch(id: id, from: db) == nil else { return false }
            try note.save(to: db)
            try entry.save(to: db, folder: folderPath)
            return true
        }
        guard isImported else { return }
        entries[id] = entry
        report.imported += 1
    }

    /// Keeps the file's version as a new note, then writes the app's version to the file.
    private mutating func resolveConflict(_ id: UUID, with file: File) async throws {
        guard let document = try load(file) else { return }
        let copy = Note.conflictCopy(of: document.body, updatedAt: file.modified)
        var entry = entries[id] ?? entryForForeignFile(file, id: id, body: document.body)
        entry.path = file.path
        // Saved with the copy: if writing the file fails below, the next pass only writes it and does not make another copy.
        entry.fingerprint = file.fingerprint
        try await database.write([.notes]) { [entry, folderPath = folder.path] db in
            try copy.save(to: db)
            try entry.save(to: db, folder: folderPath)
        }
        entries[id] = entry
        conflictCopies.append(copy.id)
        report.conflicts += 1
        try await updateFile(file, of: id)
    }

    // MARK: Agreement

    /// Both sides are equal; remembers where the file is.
    private mutating func accept(_ file: File, for id: UUID) async throws {
        var entry = entries[id]
        if entry == nil, let document = try load(file) { entry = entryForForeignFile(file, id: id, body: document.body) }
        guard var entry else { return }
        entry.path = file.path
        entry.fingerprint = file.fingerprint
        try await save(entry)
    }

    /// An entry for a file that was already in the folder.
    private func entryForForeignFile(_ file: File, id: UUID, body: String) -> MirrorEntry {
        MirrorEntry(noteID: id, path: file.path, baseName: MirrorFileName.base(for: body), fingerprint: file.fingerprint, isOurs: false)
    }

    private mutating func save(_ entry: MirrorEntry) async throws {
        entries[entry.noteID] = entry
        try await database.write([]) { [folderPath = folder.path] in try entry.save(to: $0, folder: folderPath) }
    }

    private mutating func forget(_ id: UUID) async throws {
        guard let entry = entries.removeValue(forKey: id) else { return }
        releaseImages(entry.copies, of: id)
        try await database.write([]) { [folderPath = folder.path] db in
            try db.execute(sql: "DELETE FROM mirrored_note WHERE folder = ? AND noteID = ?", arguments: [folderPath, id])
        }
    }

    private func fetchNote(_ id: UUID) async throws -> Note? {
        try await database.read { try Note.fetch(id: id, from: $0) }
    }

    // MARK: Images

    /// Makes the images a note uses available on both sides.
    /// - Returns: the copies in the folder this app is responsible for.
    private mutating func syncImages(of body: String, id: UUID, directory: String, copies: [String]) -> [String] {
        let store = NoteAttachments(database: database)
        var kept: [String] = []
        for name in Set(PlainText(markdown: body).links.compactMap(NoteAttachments.name(in:))).sorted() {
            let path = Self.join(directory, "\(NoteAttachments.folderName)/\(name)")
            let original = store.folder.appending(path: name), copy = url(for: path)
            do {
                if isRegularFile(copy) {
                    if copies.contains(path) || entries.values.contains(where: { $0.copies.contains(path) }) { kept.append(path) }
                    if !isRegularFile(original) {
                        try NocthlyDatabase.makePrivateFolder(store.folder)
                        try FileManager.default.copyItem(at: copy, to: original)
                    }
                } else if isRegularFile(original) {
                    try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try FileManager.default.copyItem(at: original, to: copy)
                    kept.append(path)
                }
            } catch {
                report.failures.append("\(path): \(error.localizedDescription)")
            }
        }
        releaseImages(copies.filter { !kept.contains($0) }, of: id)
        return kept
    }

    /// Removes copies that no other note uses.
    private func releaseImages(_ copies: [String], of id: UUID) {
        for path in copies where !entries.values.contains(where: { $0.noteID != id && $0.copies.contains(path) }) {
            try? FileManager.default.removeItemIfPresent(at: url(for: path))
        }
    }

    // MARK: Files

    /// Finds the notes in the folder and its subfolders, by id. Hidden folders, such as Obsidian's trash, are skipped.
    private mutating func scan() throws -> [UUID: [File]] {
        // Listing first tells "no files" from "no permission": the enumerator ignores errors.
        guard isDirectory(""), (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) != nil,
              let enumerator = FileManager.default.enumerator(atPath: folder.path)
        else { throw StoreError.mirrorFolderUnavailable(path: folder.path) }

        var seen: [String: SeenFile] = [:]
        var files: [UUID: [File]] = [:]
        while let path = enumerator.nextObject() as? String {
            let isHidden = (path as NSString).lastPathComponent.hasPrefix(".")
            // The folder can hold many thousands of other files, and attributes are the slow part.
            guard isHidden || (path as NSString).pathExtension.lowercased() == "md" else { continue }
            let attributes = enumerator.fileAttributes ?? [:]
            let type = attributes[.type] as? FileAttributeType
            if isHidden {
                if type == .typeDirectory { enumerator.skipDescendants() }
                continue
            }
            guard type == .typeRegular, let modified = attributes[.modificationDate] as? Date else { continue }
            let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
            var file = SeenFile(modified: modified, size: size)
            if let known = seenFiles[path], known.modified == modified, known.size == size {
                file.note = known.note
            } else {
                do {
                    file.note = try readDocument(at: path).map { ($0.id, MirrorDocument.fingerprint(of: $0.body)) }
                } catch {
                    // A cloud service may not have it here yet. Its date will not change when it arrives.
                    continue
                }
            }
            seen[path] = file
            if let note = file.note {
                files[note.id, default: []].append(File(path: path, modified: modified, fingerprint: note.fingerprint))
            }
        }
        seenFiles = seen
        return files.mapValues { $0.sorted { $0.path < $1.path } }
    }

    /// `nil` when the file is not a note. Most files in a folder may not be, so only the start is read at first.
    private func readDocument(at path: String) throws -> MirrorDocument? {
        let handle = try FileHandle(forReadingFrom: url(for: path))
        defer { try? handle.close() }
        guard var data = try handle.read(upToCount: 4_096), data.starts(with: "---".utf8) || data.starts(with: "\u{FEFF}---".utf8) else { return nil }
        if let rest = try handle.readToEnd() { data.append(rest) }
        return String(data: data, encoding: .utf8).flatMap(MirrorDocument.init(parsing:))
    }

    /// The file's content, or `nil` when it is no longer what the scan saw.
    private func load(_ file: File) throws -> MirrorDocument? {
        guard let document = try readDocument(at: file.path), MirrorDocument.fingerprint(of: document.body) == file.fingerprint else { return nil }
        return document
    }

    /// The scan does not find a file that appeared since. Missing it would create a duplicate.
    private func overlookedFile(for entry: MirrorEntry?) throws -> File? {
        guard let entry, FileManager.default.fileExists(atPath: url(for: entry.path).path),
              let document = try readDocument(at: entry.path), document.id == entry.noteID
        else { return nil }
        let modified = try FileManager.default.attributesOfItem(atPath: url(for: entry.path).path)[.modificationDate] as? Date
        return File(path: entry.path, modified: modified ?? Date(), fingerprint: MirrorDocument.fingerprint(of: document.body))
    }

    /// Another app may be about to write it, or a cloud service to download it. Some services leave
    /// ".Plan.md.icloud" in the place of "Plan.md" until then.
    private func isOnItsWay(_ path: String) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url(for: path).path)
        if (attributes?[.size] as? NSNumber)?.uint64Value == 0 { return true }
        let placeholder = Self.join(Self.directory(of: path), ".\((path as NSString).lastPathComponent).icloud")
        return FileManager.default.fileExists(atPath: url(for: placeholder).path)
    }

    private func isRegularFile(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType == .typeRegular
    }

    private func isDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url(for: path).path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// Writes a complete file in one step and never over an existing one.
    private func createFile(_ text: String, at path: String) throws {
        let temporary = url(for: temporaryPath(beside: path))
        try Data(text.utf8).write(to: temporary)
        do {
            try FileManager.default.moveItem(at: temporary, to: url(for: path))
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }

    private func move(_ source: String, to destination: String) throws {
        guard source != destination else { return }
        guard Self.isSameName(source, destination) else {
            return try FileManager.default.moveItem(at: url(for: source), to: url(for: destination))
        }
        // Where case is ignored, a file cannot be moved over itself.
        let temporary = temporaryPath(beside: source)
        try FileManager.default.moveItem(at: url(for: source), to: url(for: temporary))
        do {
            try FileManager.default.moveItem(at: url(for: temporary), to: url(for: destination))
        } catch {
            try FileManager.default.moveItem(at: url(for: temporary), to: url(for: source))
            throw error
        }
    }

    private func availablePath(for baseName: String, in directory: String, replacing current: String? = nil) -> String {
        let candidates = MirrorFileName.numbered(baseName).lazy.map { Self.join(directory, $0 + ".md") }
        return candidates.first { path in
            current.map { Self.isSameName(path, $0) } == true || !FileManager.default.fileExists(atPath: url(for: path).path)
        } ?? temporaryPath(beside: Self.join(directory, baseName))
    }

    private func temporaryPath(beside path: String) -> String {
        Self.join(Self.directory(of: path), ".nocthly-\(UUID().uuidString)")
    }

    private func url(for path: String) -> URL { path.isEmpty ? folder : folder.appending(path: path) }

    private static func isSameName(_ left: String, _ right: String) -> Bool { left.lowercased() == right.lowercased() }
    private static func directory(of path: String) -> String { (path as NSString).deletingLastPathComponent }
    private static func name(of path: String) -> String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
    private static func join(_ directory: String, _ name: String) -> String { directory.isEmpty ? name : "\(directory)/\(name)" }
}
