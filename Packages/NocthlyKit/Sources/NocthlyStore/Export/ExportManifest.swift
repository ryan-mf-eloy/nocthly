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
        var folder: String
        /// The name the app gave the folder. One called something else was renamed by the person.
        var baseName: String
        var stamp = ""
        /// By "notes", "transcript" or the id of an image.
        var files: [String: File] = [:]

        var url: URL { URL(filePath: root, directoryHint: .isDirectory).appending(path: folder, directoryHint: .isDirectory) }
    }

    /// By the id of the meeting.
    var meetings: [String: Entry] = [:]

    static func fingerprint(of data: Data) -> Int64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        data.withUnsafeBytes { bytes in
            for byte in bytes { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        }
        return Int64(bitPattern: hash)
    }

    // MARK: Disk

    /// Empty when there is none or it cannot be read: folders are recognised by what is inside.
    init(contentsOf url: URL) {
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(ExportManifest.self, from: data) { self = saved }
    }

    func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
