import Foundation
import NocthlyCore

/// Writes one meeting to its folder. Only what the manifest says is the app's, and still is as it was left, is replaced
/// or removed.
struct MeetingFolder: Sendable {
    let root: URL
    let record: MeetingRecord
    /// Where the app keeps the images.
    let images: URL
    let userName: String

    /// Can block for as long as the drive does.
    func write(_ entry: ExportManifest.Entry?, stamp: String) throws -> ExportManifest.Entry {
        try FolderAccess.prepare(root)
        var entry = try located(entry)
        let folder = entry.url

        // Images first, since the texts link to them.
        var names: [UUID: String] = [:]
        for shot in record.shots {
            let role = shot.id.uuidString, source = images.appending(path: shot.fileName)
            if let known = entry.files[role], SafeFile.exists(folder.appending(path: known.name)) {
                names[shot.id] = known.name
            } else if let data = try? Data(contentsOf: source) {
                let name = try SafeFile.create(data, named: MeetingDocument.imageName(at: shot.time), extension: source.pathExtension, in: folder)
                entry.files[role] = .init(name: name, fingerprint: ExportManifest.fingerprint(of: data))
                names[shot.id] = name
            }
        }

        let document = MeetingDocument(record: record, images: names, userName: userName)
        try write(document.notes, as: "notes", named: L("Notas", "Notes"), in: folder, of: &entry)
        if !record.segments.isEmpty {
            try write(document.transcript, as: "transcript", named: L("Transcrição", "Transcript"), in: folder, of: &entry)
        }

        // Deleted in the app. The texts no longer link to them.
        let current = Set(record.shots.map(\.id.uuidString))
        for (role, file) in entry.files where UUID(uuidString: role) != nil && !current.contains(role) {
            try SafeFile.remove(folder.appending(path: file.name), ifStill: file.fingerprint)
            entry.files[role] = nil
        }
        entry.stamp = stamp
        return entry
    }

    private func write(_ text: String, as role: String, named name: String, in folder: URL, of entry: inout ExportManifest.Entry) throws {
        let data = Data(text.utf8), fingerprint = ExportManifest.fingerprint(of: data)
        if let known = entry.files[role], SafeFile.exists(folder.appending(path: known.name)) {
            let url = folder.appending(path: known.name), current = ExportManifest.fingerprint(of: try Data(contentsOf: url))
            if current == fingerprint || current == known.fingerprint {
                if current != fingerprint { try data.write(to: url, options: .atomic) }
                entry.files[role]?.fingerprint = fingerprint
                return
            }
            // The person wrote in it. Theirs stays, and the new one goes beside it.
        }
        entry.files[role] = .init(name: try SafeFile.create(data, named: name, extension: "md", in: folder), fingerprint: fingerprint)
    }

    // MARK: The folder

    static func baseName(for meeting: Meeting) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let day = calendar.dateComponents([.year, .month, .day], from: meeting.startedAt)
        func padded(_ value: Int?, _ length: Int) -> String {
            let digits = String(value ?? 0)
            return String(repeating: "0", count: max(0, length - digits.count)) + digits
        }
        let title = MirrorFileName.safe(meeting.title)
        return "\(padded(day.year, 4))-\(padded(day.month, 2))-\(padded(day.day, 2)) " + (title.isEmpty ? L("Reunião", "Meeting") : title)
    }

    private func located(_ entry: ExportManifest.Entry?) throws -> ExportManifest.Entry {
        let baseName = Self.baseName(for: record.meeting)
        if var entry, FolderAccess.isFolder(entry.url) {
            rename(&entry, to: baseName)
            return entry
        }
        // Renamed by the person, or written before the manifest was lost. The day narrows the search when nothing says
        // that there is one.
        let day = String(baseName.prefix(10))
        if let name = try Self.name(of: record.meeting.id, in: root, where: { entry != nil || $0.hasPrefix(day) }) {
            let isOurs = MirrorFileName.isDerived(name, from: baseName)
            return .init(root: root.path, folder: name, baseName: isOurs ? baseName : "", files: entry?.files ?? [:])
        }
        for name in MirrorFileName.numbered(baseName) {
            let url = root.appending(path: name, directoryHint: .isDirectory)
            guard !SafeFile.exists(url) else { continue }
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            return .init(root: root.path, folder: name, baseName: baseName)
        }
        throw CocoaError(.fileWriteUnknown)
    }

    /// The content is right under any name, so a name that could not change is no reason to stop.
    private func rename(_ entry: inout ExportManifest.Entry, to baseName: String) {
        guard baseName != entry.baseName, !entry.baseName.isEmpty, MirrorFileName.isDerived(entry.folder, from: entry.baseName),
              baseName.lowercased() != entry.baseName.lowercased(),
              let name = MirrorFileName.numbered(baseName).first(where: { !SafeFile.exists(root.appending(path: $0)) }),
              (try? FileManager.default.moveItem(at: entry.url, to: root.appending(path: name, directoryHint: .isDirectory))) != nil
        else { return }
        entry.folder = name
        entry.baseName = baseName
    }

    /// The folder of a meeting, whatever it is called: one of its files says whose it is.
    static func name(of id: UUID, in root: URL, where isCandidate: (String) -> Bool = { _ in true }) throws -> String? {
        let line = MeetingDocument.idLine(id)
        return try FileManager.default.contentsOfDirectory(atPath: root.path).sorted().first { name in
            guard isCandidate(name), !name.hasPrefix(".") else { return false }
            return ["Notas.md", "Notes.md"].contains { file in
                guard let handle = try? FileHandle(forReadingFrom: root.appending(path: "\(name)/\(file)")) else { return false }
                defer { try? handle.close() }
                let start = (try? handle.read(upToCount: 512)) ?? Data()
                return String(decoding: start, as: UTF8.self).contains(line)
            }
        }
    }
}

/// File work that never replaces or removes what somebody else wrote.
enum SafeFile {
    static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Writes a complete file in one step, under the first name that is free: "Name.md", "Name 2.md"… A file that
    /// already says the same is taken for it.
    /// - Returns: the name.
    static func create(_ data: Data, named name: String, extension fileExtension: String, in folder: URL) throws -> String {
        try place(named: name, extension: fileExtension, in: folder, isSame: { (try? Data(contentsOf: $0)) == data }) { try data.write(to: $0) }
    }

    /// Copies a file and reads both again to compare them.
    static func copy(_ source: URL, to folder: URL) throws -> String {
        let name = source.deletingPathExtension().lastPathComponent
        return try place(named: name, extension: source.pathExtension, in: folder, isSame: { isSame(source, $0) }) { copy in
            try FileManager.default.copyItem(at: source, to: copy)
            guard isSame(source, copy) else { throw CocoaError(.fileWriteUnknown) }
        }
    }

    static func isSame(_ first: URL, _ second: URL) -> Bool {
        FileManager.default.contentsEqual(atPath: first.path, andPath: second.path)
    }

    private static func place(
        named name: String, extension fileExtension: String, in folder: URL, isSame: (URL) -> Bool, write: (URL) throws -> Void
    ) throws -> String {
        let temporary = folder.appending(path: ".nocthly-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temporary) }
        var isWritten = false
        for candidate in MirrorFileName.numbered(name) {
            let file = fileExtension.isEmpty ? candidate : "\(candidate).\(fileExtension)", url = folder.appending(path: file)
            if exists(url) {
                if isSame(url) { return file }
                continue
            }
            if !isWritten {
                try write(temporary)
                isWritten = true
            }
            do {
                try FileManager.default.moveItem(at: temporary, to: url)
                return file
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                continue
            }
        }
        throw CocoaError(.fileWriteUnknown)
    }

    static func remove(_ url: URL, ifStill fingerprint: Int64) throws {
        guard exists(url), ExportManifest.fingerprint(of: try Data(contentsOf: url)) == fingerprint else { return }
        try FileManager.default.removeItemIfPresent(at: url)
    }

    static func removeIfEmpty(_ folder: URL) {
        guard (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.isEmpty == true else { return }
        try? FileManager.default.removeItem(at: folder)
    }
}
