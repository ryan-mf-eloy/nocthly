import Foundation
import NocthlyCore
import Observation

/// Moves what is in one folder to another and tells how many files went. `nil` while the app cannot do it.
typealias StorageMover = @Sendable (_ from: URL, _ to: URL) async throws -> Int

/// The general folder: the places it can be in, the one in use and what happens to the files when it changes.
@Observable
final class StorageModel {
    struct Offer: Equatable {
        var from: URL
        /// Chosen after it and left again while the offer waited. Something may have been saved there.
        var passed: [URL] = []
        var to: URL
        var isMoving = false
        var problem: String?
    }

    /// Empty until read.
    private(set) var places: [StorageLocation] = []
    /// `nil` until checked.
    private(set) var isAvailable: Bool?
    /// The folder has just changed, and what is in the old one can come along.
    private(set) var offer: Offer?

    @ObservationIgnored private let storage: any StorageLocating
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let mover: StorageMover?

    init(storage: any StorageLocating, settings: SettingsStore, mover: StorageMover?) {
        self.storage = storage
        self.settings = settings
        self.mover = mover
    }

    var folder: URL { settings.settings.storageFolder }

    /// The place the folder is in. Any other folder is on this Mac.
    var chosen: StorageLocation? { drive(of: folder) ?? places.first { $0.service == nil } }

    /// A folder of the person on this Mac. Its place is already chosen, so clicking the place again does not leave it.
    var isOwnFolderHere: Bool { drive(of: folder) == nil && folder != AppSettings.standardStorageFolder }

    /// The names of the drives that get files. Captures and notes can have a folder of their own, in another one.
    var drivesInUse: [String] {
        // Only the start of each path matters, so the disk is not asked anything.
        let folders = StorageArea.allCases.compactMap { settings.settings.folder(for: $0, exists: { _ in false }) }
        return folders.compactMap { drive(of: $0)?.name }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    private func drive(of folder: URL) -> StorageLocation? {
        places.filter { place in place.service != nil && place.root.map { FolderText.contains($0, folder) } == true }
            .max { ($0.root?.path.count ?? 0) < ($1.root?.path.count ?? 0) }
    }

    /// What is wrong, when files cannot be written in the folder. Without its drive's app, or on a disk that is not
    /// connected, only the folder can be blamed.
    var problem: String? {
        guard isAvailable == false else { return nil }
        guard let drive = drive(of: folder) else { return L("A pasta não está disponível", "The folder is not available") }
        return L("\(drive.name) indisponível", "\(drive.name) is offline")
    }

    // MARK: - Reading

    /// Only looks at names, so macOS asks nothing.
    func load() async { places = await storage.locations() }

    /// Also tries the folder. The first time in a drive this takes as long as the question of macOS.
    func check() async {
        let folder = folder
        await load()
        let isAvailable = await storage.isAvailable(folder)
        guard !Task.isCancelled, folder == self.folder else { return }
        self.isAvailable = isAvailable
    }

    // MARK: - Choosing

    /// - Returns: whether the place is here. One that is not leads to its page instead.
    func choose(_ place: StorageLocation) -> Bool {
        guard let folder = place.folder else { return false }
        guard place.id != chosen?.id else { return true }
        use(place.service == nil ? nil : folder)
        return true
    }

    /// `nil` goes back to the usual folder.
    func use(_ folder: URL?) {
        let old = self.folder
        settings.settings.storage.folder = folder
        guard self.folder != old else { return }
        isAvailable = nil
        guard mover != nil else { return }
        // While the offer waits the files are still in the first folder, whatever was chosen after it.
        let waiting = offer.flatMap { $0.isMoving ? nil : $0 }
        let from = waiting?.from ?? old
        guard from != self.folder else { return offer = nil }
        let passed = (waiting.map { $0.passed + [old] } ?? []).filter { $0 != self.folder && $0 != from }
        offer = Offer(from: from, passed: passed.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }, to: self.folder)
    }

    // MARK: - Moving

    func dismissOffer() {
        if offer?.isMoving != true { offer = nil }
    }

    /// - Returns: how many files went, or `nil` when it failed. The reason is in the offer, which stays.
    func move() async -> Int? {
        guard let mover, let current = offer, !current.isMoving else { return nil }
        offer?.isMoving = true
        offer?.problem = nil
        do {
            var count = 0
            for folder in [current.from] + current.passed { count += try await mover(folder, current.to) }
            settle(current)
            return count
        } catch {
            settle(current, problem: error.localizedDescription)
            return nil
        }
    }

    /// The folder may have changed again meanwhile, and then the offer on screen is another one.
    private func settle(_ moved: Offer, problem: String? = nil) {
        guard offer?.from == moved.from, offer?.to == moved.to else { return }
        offer = problem.map { Offer(from: moved.from, passed: moved.passed, to: moved.to, problem: $0) }
    }
}

/// Paths the way people read them.
nonisolated enum FolderText {
    static func path(_ url: URL, home: URL = .homeDirectory) -> String {
        let trimmed = plain(url), base = plain(home)
        guard trimmed == base || trimmed.hasPrefix(base + "/") else { return trimmed }
        return "~" + trimmed.dropFirst(base.count)
    }

    static func contains(_ root: URL, _ folder: URL) -> Bool {
        let path = plain(folder), root = plain(root)
        return path == root || path.hasPrefix(root + "/")
    }

    /// The names from a place to a folder: "Meu Drive", "Nocthly". Folders of macOS have the names Finder shows.
    /// - Parameter root: of the drive the folder is in; the home folder otherwise.
    static func crumbs(_ url: URL, from root: URL?, home: URL = .homeDirectory) -> [String] {
        let start = root.flatMap { contains($0, url) ? $0 : nil }
        var folder = url.standardizedFileURL, names: [String] = []
        let last = plain(start ?? home)
        while plain(folder) != last, folder.pathComponents.count > 1 {
            names.insert(name(of: folder), at: 0)
            folder.deleteLastPathComponent()
        }
        if let start { names.insert(name(of: start), at: 0) }
        return names
    }

    private static func name(of folder: URL) -> String {
        let shown = FileManager.default.displayName(atPath: plain(folder))
        return shown.isEmpty ? folder.lastPathComponent : shown
    }

    private static func plain(_ url: URL) -> String {
        let path = url.standardizedFileURL.path(percentEncoded: false)
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
