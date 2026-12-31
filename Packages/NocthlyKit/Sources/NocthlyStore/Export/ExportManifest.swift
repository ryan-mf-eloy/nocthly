import Foundation

/// What the app wrote in the person's folders. It stays with the database, not in the drive: a file that is not in it
/// belongs to somebody else.
struct ExportManifest: Codable, Hashable, Sendable {
    struct File: Codable, Hashable, Sendable {
        var name: String
        /// Of what was written. A file that is something else now was edited by the person.
        var fingerprint: Int64
    }

    struct Entry: Codable, Hashable, Sendable {
        /// The folder of all meetings. Each one stays in the folder it was first written to, until moved.
        var root: String
        /// Where it is in there: "2026-07-30 Title", or "Project/2026-07-30 Title".
        var folder: String
        /// The name the app gave the folder. One called something else was renamed by the person.
        var baseName: String
        /// The id of the project it was put with. Where it is can be somewhere else, if the person took it there.
        var project: String?
        var stamp = ""
        /// By "notes", "transcript" or the id of an image.
        var files: [String: File] = [:]

        var url: URL { URL(filePath: root, directoryHint: .isDirectory).appending(path: folder, directoryHint: .isDirectory) }
        var name: String { folder.split(separator: "/").last.map(String.init) ?? folder }
        /// The folder around it. Empty right in the root.
        var group: String { String(folder.dropLast(name.count + 1)) }
    }

    /// The folder of a project, with its meetings.
    struct ProjectFolder: Codable, Hashable, Sendable {
        var name: String
        /// The name the app gave it. Empty when it is the person's.
        var baseName: String
        /// What the disk calls the folder the app made, whatever its name is now. It takes that one away when nothing is
        /// left in it, and never one of the person.
        var made: UInt64?

        /// Whether the app gave it a name that is not this one. Most disks take "acme" and "Acme" for the same.
        func isOutdated(for baseName: String) -> Bool { !self.baseName.isEmpty && self.baseName.lowercased() != baseName.lowercased() }
    }

    /// By the id of the meeting.
    var meetings: [String: Entry] = [:]
    /// By the folder of all meetings and then the id of the project.
    var projects: [String: [String: ProjectFolder]] = [:]
    /// Meetings that had ended by then were there before the app began to write: only the person sends those to a folder.
    var since: Date?

    init() {}

    mutating func put(_ library: MeetingLibrary) {
        meetings.merge(library.meetings) { $1 }
        projects[library.root.path] = library.projects.isEmpty ? nil : library.projects
    }

    /// Forgets the meetings that no longer exist.
    mutating func prune(to ids: Set<String>) { meetings = meetings.filter { ids.contains($0.key) } }

    static func fingerprint(of data: Data) -> Int64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        data.withUnsafeBytes { bytes in
            for byte in bytes { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        }
        return Int64(bitPattern: hash)
    }

    // MARK: Disk

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        meetings = try values.decode([String: Entry].self, forKey: .meetings)
        // It was written before there were projects, or by a version without them.
        projects = try values.decodeIfPresent([String: [String: ProjectFolder]].self, forKey: .projects) ?? [:]
        since = try values.decodeIfPresent(Date.self, forKey: .since)
    }

    /// Empty when there is none or it cannot be read: folders are recognised by what is inside.
    init(contentsOf url: URL) {
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(ExportManifest.self, from: data) { self = saved }
    }

    func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try NocthlyDatabase.writePrivateFile(encoder.encode(self), to: url)
    }
}
