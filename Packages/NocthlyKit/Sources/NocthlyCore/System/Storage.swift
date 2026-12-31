import Foundation

/// What Nocthly also keeps as files of the person's own, each in its subfolder. The app's database is not one of them:
/// it never leaves the Mac, and works when a drive is offline.
public enum StorageArea: String, CaseIterable, Codable, Sendable {
    case meetings, captures, notes

    /// Chosen when the folder is made. A folder that exists already is kept, whatever the language is now.
    public var folderNames: [String] {
        switch self {
        case .meetings: ["Reuniões", "Meetings"]
        case .captures: ["Capturas", "Captures"]
        case .notes: ["Notas", "Notes"]
        }
    }

    /// Its subfolder of a general folder: the one that is there, or the one to make.
    /// - Parameter exists: whether a folder is there already.
    public func folder(
        in root: URL, exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> URL {
        let folders = folderNames.map { root.appending(path: $0, directoryHint: .isDirectory) }
        return folders.first(where: exists) ?? root.appending(path: newFolderName, directoryHint: .isDirectory)
    }

    var newFolderName: String {
        switch self {
        case .meetings: L("Reuniões", "Meetings")
        case .captures: L("Capturas", "Captures")
        case .notes: L("Notas", "Notes")
        }
    }
}

/// A place to keep files: this Mac, or the folder that the app of a cloud drive keeps in sync.
///
/// Nocthly only writes files. Sending them to the cloud is the work of the drive's own app, so there is no account to
/// connect and no key to keep.
public struct StorageLocation: Hashable, Identifiable, Sendable {
    /// `mac`, or the id of the drive's mark: `icloud`, `google-drive`, `dropbox`, `onedrive`, `box`. With several
    /// accounts of one drive, the account follows after a colon.
    public var id: String
    public var name: String
    /// The account, when there is more than one of the same drive.
    public var account: String?
    /// Where files can be written, e.g. "~/Library/CloudStorage/GoogleDrive-…/My Drive". `nil` when the drive's app is
    /// not on this Mac.
    public var root: URL?
    /// Where to get the drive's app.
    public var website: URL?

    public init(id: String, name: String, account: String? = nil, root: URL?, website: URL? = nil) {
        self.id = id
        self.name = name
        self.account = account
        self.root = root
        self.website = website
    }

    public static let macID = "mac"
    public var isInstalled: Bool { root != nil }
    /// Catalog id of the mark to draw. `nil` for this Mac, which has a symbol.
    public var service: String? { id == Self.macID ? nil : String(id.prefix { $0 != ":" }) }
    /// The folder that choosing this place starts with.
    public var folder: URL? { root?.appending(path: "Nocthly", directoryHint: .isDirectory) }
}

public protocol StorageLocating: Sendable {
    /// This Mac first, then the drives that are here, then those that could be.
    /// It only looks at names, so macOS asks the person nothing.
    func locations() async -> [StorageLocation]
    /// Whether files can be written there now, by writing one and removing it. A drive that is signed out keeps its
    /// folder and refuses new files. The first time in each drive, macOS asks the person and this waits for the answer:
    /// only call it for the folder they chose.
    func isAvailable(_ folder: URL) async -> Bool
}

public protocol StorageMoving: Sendable {
    /// Takes what the app wrote in one general folder to another. Each file is copied, compared and only then removed;
    /// files of others stay. Call it once the settings have the new folder.
    /// - Returns: how many files went. When some had to stay it throws, and the error says so to the person.
    func move(from: URL, to: URL) async throws -> Int
}

extension AppSettings {
    /// Used until the person chooses another. Of the usual folders, the only one macOS asks nothing about.
    public static var standardStorageFolder: URL {
        #if os(macOS)
        URL.picturesDirectory.appending(path: "Nocthly", directoryHint: .isDirectory)
        #else
        URL.homeDirectory.appending(path: "Pictures/Nocthly", directoryHint: .isDirectory)
        #endif
    }

    public var storageFolder: URL { storage.folder ?? Self.standardStorageFolder }

    /// Where the files of an area go, or `nil` when the person does not want them. An area with a folder of its own,
    /// such as the vault of Obsidian for the notes, goes there and not to the general one.
    /// - Parameter exists: whether a folder is there already.
    public func folder(
        for area: StorageArea, exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> URL? {
        switch area {
        case .captures: if let own = capture.folder { return own }
        case .notes:
            if let own = notes.mirrorFolder { return own }
            guard storage.keepsNotes else { return nil }
        case .meetings: guard storage.keepsMeetings else { return nil }
        }
        return area.folder(in: storageFolder, exists: exists)
    }
}
