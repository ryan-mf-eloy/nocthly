import Foundation
import GRDB
import NocthlyCore

/// Each kind of thing in a folder of its own: Markdown to read, JSON with all of it to take elsewhere.
public struct DataExporter: DataExporting {
    /// Meetings one by one, conversations too: they can be large.
    private struct MeetingFile: Encodable {
        var meeting: Meeting
        var segments: [TranscriptSegment]
        var insights: [MeetingInsight]
        var shots: [MeetingShot]
    }

    private struct ConversationFile: Encodable {
        var conversation: Conversation
        var messages: [ChatMessage]
        /// What the person did on the widgets of the answers.
        var deeds: [WidgetDeed]?
    }

    /// Without its address and command, where people also put keys.
    private struct ConnectionFile: Encodable {
        var name: String
        var catalogID: String?
        var account: String?
        var isEnabled: Bool
        var policies: [String: ToolPolicy]
    }

    private let database: NocthlyDatabase
    private let settings: @Sendable () -> AppSettings
    private let skills: URL?
    private let now: @Sendable () -> Date

    /// - Parameter skills: the folder with those of the person.
    public init(database: NocthlyDatabase, skills: URL? = nil, now: @escaping @Sendable () -> Date = { Date() }, settings: @escaping @Sendable () -> AppSettings) {
        self.database = database
        self.skills = skills
        self.now = now
        self.settings = settings
    }

    public func export(to folder: URL) async throws -> URL {
        let name = "Nocthly " + String(now().formatted(.iso8601.year().month().day()).prefix(10))
        // What a quit in the middle leaves must not pass for everything, or the person could erase the rest.
        let unfinished = "\(name) (\(L("incompleto", "incomplete")))"
        let root = try await FolderAccess.run(in: folder) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return try Self.makeFolder(named: unfinished, in: folder)
        }
        do {
            try await write(to: root)
            return try await FolderAccess.run(in: folder) {
                let place = try Self.free(name, in: folder)
                try FileManager.default.moveItem(at: root, to: place)
                return place
            }
        } catch {
            // It is new, so all that is in it is from here.
            _ = try? await FolderAccess.run(in: root) { try FileManager.default.removeItem(at: root) }
            throw error
        }
    }

    private func write(to root: URL) async throws {
        try await writeMeetings(to: root.appending(path: L("Reuniões", "Meetings")))
        try await writeNotes(to: root.appending(path: L("Notas", "Notes")))
        try await writeConversations(to: root.appending(path: L("Conversas", "Conversations")))
        try await writeClips(to: root.appending(path: L("Copiados", "Clipboard")))
        try await writePersonal(to: root.appending(path: L("Assistente", "Assistant")))
        try await write(ProjectStore(database: database).projects(), named: L("Projetos", "Projects"), in: root)
        try await write(CaptureStore(database: database).captures(limit: .max), named: L("Capturas", "Captures"), in: root)
        let connections = try await ConnectionStore(database: database).connections().map {
            ConnectionFile(name: $0.name, catalogID: $0.catalogID, account: $0.account, isEnabled: $0.isEnabled, policies: $0.policies)
        }
        try await write(connections, named: L("Conexões", "Connections"), in: root)
    }

    private func writeMeetings(to folder: URL) async throws {
        let store = MeetingStore(database: database), userName = settings().general.userName
        for id in try await ids(of: "meeting") {
            guard let record = try await store.record(id: id) else { continue }
            let images = database.meetingsFolder.appending(path: id.uuidString)
            let data = try Self.json(MeetingFile(meeting: record.meeting, segments: record.segments, insights: record.insights, shots: record.shots))
            try await work(in: folder) {
                let place = try Self.makeFolder(named: MeetingFolder.baseName(for: record.meeting), in: folder)
                var entry = ExportManifest.Entry(root: folder.path, folder: place.lastPathComponent, baseName: place.lastPathComponent)
                try MeetingFolder(record: record, images: images, userName: userName).write(&entry)
                _ = try SafeFile.create(data, named: L("Reunião", "Meeting"), extension: "json", in: place)
                // Only there when the person keeps the audio.
                let files = try? FileManager.default.contentsOfDirectory(at: images, includingPropertiesForKeys: nil)
                for audio in files ?? [] where audio.pathExtension == "m4a" {
                    try FileManager.default.copyItem(at: audio, to: place.appending(path: audio.lastPathComponent))
                }
            }
        }
    }

    private func writeNotes(to folder: URL) async throws {
        let store = NoteStore(database: database)
        var notes: [Note] = []
        for id in try await ids(of: "note") {
            guard let note = try await store.note(id: id) else { continue }
            notes.append(note)
            try await work(in: folder) {
                _ = try SafeFile.create(Data(note.body.utf8), named: MirrorFileName.base(for: note.body), extension: "md", in: folder)
            }
        }
        guard !notes.isEmpty else { return }
        try await write(notes, named: "notes", in: folder)
        // Under the same name, which is how the notes point to them.
        let attachments = NoteAttachments(database: database).folder
        guard FolderAccess.isFolder(attachments) else { return }
        try await work(in: folder) {
            try FileManager.default.copyItem(at: attachments, to: folder.appending(path: attachments.lastPathComponent))
        }
    }

    private func writeConversations(to folder: URL) async throws {
        let store = ConversationStore(database: database)
        for id in try await ids(of: "conversation") {
            guard let conversation = try await store.conversation(id: id) else { continue }
            let title = MirrorFileName.safe(conversation.title)
            let messages = try await store.messages(in: id), deeds = try await store.deeds(in: id)
            let data = try Self.json(ConversationFile(conversation: conversation, messages: messages, deeds: deeds.isEmpty ? nil : deeds))
            try await work(in: folder) {
                _ = try SafeFile.create(data, named: title.isEmpty ? L("Conversa", "Conversation") : title, extension: "json", in: folder)
            }
            // By id, which is how the messages point to them.
            for file in messages.flatMap(\.files) {
                guard let copy = await AttachmentStore(database: database).url(for: file.id) else { continue }
                let place = folder.appending(path: L("Arquivos", "Files")).appending(path: file.id.uuidString)
                // The same one may be in a question that was asked twice.
                guard !SafeFile.exists(place.appending(path: copy.lastPathComponent)) else { continue }
                try await work(in: place) { try FileManager.default.copyItem(at: copy, to: place.appending(path: copy.lastPathComponent)) }
            }
        }
    }

    private func writeClips(to folder: URL) async throws {
        let store = ClipStore(database: database)
        var clips: [Clip] = []
        for id in try await ids(of: "clip") {
            guard let clip = try await store.clip(id: id) else { continue }
            clips.append(clip)
            // The list has the text, but only the beginning of a very long one.
            if clip.kind == .text, clip.text.utf8.count >= ClipStore.shortenedLength, let payload = try await store.payload(of: id) {
                let parts = payload.items.compactMap { $0.representations.first { $0.type == "public.utf8-plain-text" }?.data }
                let whole = Data(parts.joined(separator: Data("\n".utf8)))
                if whole.count > clip.text.utf8.count {
                    try await work(in: folder) { try whole.write(to: folder.appending(path: "\(id.uuidString).txt")) }
                }
            }
            // Here goes what only a file can hold.
            guard clip.kind == .image, let image = store.imageURL(for: id) else { continue }
            try await work(in: folder) {
                try FileManager.default.copyItem(at: image, to: folder.appending(path: "\(id.uuidString).\(Self.imageExtension(of: image))"))
            }
        }
        if !clips.isEmpty { try await write(clips, named: "clips", in: folder) }
    }

    /// One page to read, the same in JSON, and the texts the person wrote. The files and folders are theirs already.
    private func writePersonal(to folder: URL) async throws {
        if let skills, let names = try? FileManager.default.contentsOfDirectory(atPath: skills.path).filter({ !$0.hasPrefix(".") }), !names.isEmpty {
            try await work(in: folder) { try FileManager.default.copyItem(at: skills, to: folder.appending(path: "Skills")) }
        }
        let knowledge = KnowledgeStore(database: database, files: nil)
        let general = settings().general, sources = try await knowledge.sources(in: nil)
        let file = PersonalFile(
            userName: general.userName, userAliases: general.userAliases, instructions: settings().ai.instructions, preferences: settings().assistant,
            terms: try await GlossaryStore(database: database).terms(in: nil), memories: try await MemoryStore(database: database).memories(in: nil),
            knowledge: sources.map { .init(title: $0.title, kind: $0.kind, path: $0.url?.path, projectID: $0.projectID) }
        )
        guard !file.isEmpty else { return }
        let names = Dictionary(try await ProjectStore(database: database).projects().map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let page = Data(file.page { $0.flatMap { names[$0] } }.utf8), data = try Self.json(file), name = L("Assistente", "Assistant")
        try await work(in: folder) {
            _ = try SafeFile.create(page, named: name, extension: "md", in: folder)
            _ = try SafeFile.create(data, named: name, extension: "json", in: folder)
        }
        for source in sources where source.kind == .text {
            guard let text = try await knowledge.text(of: source.id) else { continue }
            let title = MirrorFileName.safe(source.title), folder = folder.appending(path: L("Conhecimento", "Knowledge"))
            try await work(in: folder) {
                _ = try SafeFile.create(Data(text.utf8), named: title.isEmpty ? L("Texto", "Text") : title, extension: "md", in: folder)
            }
        }
    }

    // MARK: Pieces

    private func ids(of table: String) async throws -> [UUID] {
        try await database.read { try UUID.fetchAll($0, sql: "SELECT id FROM \(table) ORDER BY pk") }
    }

    private func write(_ items: [some Encodable], named name: String, in folder: URL) async throws {
        guard !items.isEmpty else { return }
        let data = try Self.json(items)
        try await work(in: folder) { _ = try SafeFile.create(data, named: name, extension: "json", in: folder) }
    }

    /// Makes the folder too, so that there is none for what does not exist.
    private func work(in folder: URL, _ work: @escaping @Sendable () throws -> Void) async throws {
        try Task.checkCancellation()
        try await FolderAccess.run(in: folder, within: .seconds(120)) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try work()
        }
    }

    private static func free(_ name: String, in folder: URL) throws -> URL {
        guard let free = MirrorFileName.numbered(name).lazy.map({ folder.appending(path: $0, directoryHint: .isDirectory) }).first(where: { !SafeFile.exists($0) })
        else { throw CocoaError(.fileWriteUnknown) }
        return free
    }

    private static func makeFolder(named name: String, in folder: URL) throws -> URL {
        let free = try free(name, in: folder)
        try FileManager.default.createDirectory(at: free, withIntermediateDirectories: false)
        return free
    }

    private static func json(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(value)
    }

    /// What was copied has no name, only what it begins with.
    private static func imageExtension(of file: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return "png" }
        defer { try? handle.close() }
        let start = [UInt8]((try? handle.read(upToCount: 4)) ?? Data())
        if start.starts(with: [0xFF, 0xD8]) { return "jpg" }
        if start.starts(with: [0x49, 0x49]) || start.starts(with: [0x4D, 0x4D]) { return "tiff" }
        if start.starts(with: Array("GIF8".utf8)) { return "gif" }
        return "png"
    }
}
