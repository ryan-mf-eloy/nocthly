import Foundation
import NocthlyCore

/// The skills of this Mac. Those of the person live in a folder of the app. Those other programs share are only read, where they
/// are, and only count when the person turns them on.
public actor SkillLibrary: SkillsService {
    private static let largestText = 400_000
    private static let largestFolder = 50_000_000
    private static let mostFiles = 500
    private static let mostFolders = 2_000
    private static let deepest = 4
    private static let ignored: Set<String> = [".git", "node_modules", ".build", "__pycache__", ".venv"]

    private let own: URL
    private let shared: [(Skill.Place, URL)]
    /// What the person turned on and off, by `Skill.id`.
    private let choices: @Sendable () -> [String: Bool]
    private let broadcaster = ChangeBroadcaster<Void>()

    /// - Parameter home: where the folders that programs share are.
    public init(folder: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser, choices: @escaping @Sendable () -> [String: Bool]) {
        own = folder
        shared = [(.agents, home.appending(path: ".agents/skills")), (.claude, home.appending(path: ".claude/skills"))]
        self.choices = choices
    }

    public nonisolated func changes() -> AsyncStream<Void> { broadcaster.stream() }

    public func skills() -> [Skill] {
        let choices = choices()
        var known: Set<String> = [], ids: Set<String> = []
        return ([(.own, own)] + shared).flatMap { place, root in
            Self.folders(in: root).compactMap { folder -> Skill? in
                guard let file = try? Self.read(folder), known.insert(folder.resolvingSymlinksInPath().path).inserted else { return nil }
                var skill = Skill(name: file.name, title: file.title, about: file.about, folder: folder, place: place)
                guard ids.insert(skill.id).inserted else { return nil }
                skill.isOn = choices[skill.id] ?? (place == .own)
                return skill
            }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        }
    }

    public func text(of skill: Skill) throws -> SkillText {
        let file = try Self.read(skill.folder)
        return SkillText(title: skill.displayName, about: file.about, instructions: file.instructions, files: Self.files(of: skill.folder))
    }

    public func file(_ path: String, of skill: Skill) throws -> String {
        // Nothing outside its folder, not even by a link.
        let root = skill.folder.resolvingSymlinksInPath().standardizedFileURL
        let url = root.appending(path: path).resolvingSymlinksInPath().standardizedFileURL
        guard url.path.hasPrefix(root.path + "/") else { throw SkillProblem.missing }
        return try Self.contents(of: url)
    }

    @discardableResult public func add(_ url: URL) throws -> [Skill] {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else { throw SkillProblem.missing }
        var added: [URL] = []
        if isFolder.boolValue {
            let found = Self.folders(in: url, includingItself: true)
            guard !found.isEmpty else { throw SkillProblem.notASkill }
            var failure: (any Error)?
            for folder in found {
                do { added.append(try copy(folder)) } catch { failure = error }
            }
            if added.isEmpty, let failure { throw failure }
        } else if url.lastPathComponent.caseInsensitiveCompare(SkillFile.fileName) == .orderedSame {
            added = [try copy(url.deletingLastPathComponent())]
        } else if let archive = Self.archive(at: url) {
            let place = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            defer { try? FileManager.default.removeItem(at: place) }
            let folder = place.appending(path: url.deletingPathExtension().lastPathComponent, directoryHint: .isDirectory)
            try Self.expand(archive, to: folder)
            return try add(folder)
        } else {
            let file = try SkillFile(Self.contents(of: url), folder: url.deletingPathExtension().lastPathComponent)
            added = [try write(file, to: free(file.name))]
        }
        broadcaster.send(())
        let paths = Set(added.map(\.lastPathComponent))
        return skills().filter { $0.place == .own && paths.contains($0.folder.lastPathComponent) }
    }

    @discardableResult public func save(_ text: SkillText, replacing skill: Skill?) throws -> Skill {
        let about = String(text.about.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Skill.longestDescription))
        guard !about.isEmpty else { throw SkillProblem.noDescription }
        let title = text.title.trimmingCharacters(in: .whitespacesAndNewlines), instructions = text.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        let wanted = Skill.name(from: title), name = wanted.isEmpty ? "skill" : wanted
        var file = SkillFile(name: name, title: title, about: about, instructions: instructions)
        let folder: URL
        if let skill, skill.place == .own, let old = try? Self.read(skill.folder) {
            // Its folder stays: what is in it may be named in the instructions, and what was turned off goes by it.
            file.rest = old.rest
            if title == skill.displayName { (file.name, file.title) = (old.name, old.title) }
            folder = skill.folder
        } else {
            folder = free(name)
        }
        _ = try write(file, to: folder)
        broadcaster.send(())
        var saved = Skill(name: file.name, title: file.title, about: about, folder: folder)
        saved.isOn = choices()[saved.id] ?? true
        return saved
    }

    public func delete(_ skill: Skill) throws {
        // Those of other programs are not ours to delete.
        guard skill.place == .own, skill.folder.deletingLastPathComponent().standardizedFileURL.path == own.standardizedFileURL.path else { return }
        if FileManager.default.fileExists(atPath: skill.folder.path) { try FileManager.default.removeItem(at: skill.folder) }
        broadcaster.send(())
    }

    // MARK: Disk

    private func write(_ file: SkillFile, to folder: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(file.text.utf8).write(to: folder.appending(path: SkillFile.fileName), options: .atomic)
        return folder
    }

    private func free(_ name: String) -> URL {
        var place = own.appending(path: name, directoryHint: .isDirectory), number = 2
        while FileManager.default.fileExists(atPath: place.path) {
            place = own.appending(path: "\(name)-\(number)", directoryHint: .isDirectory)
            number += 1
        }
        return place
    }

    /// File by file, so that links and what programs leave behind stay where they are.
    private func copy(_ folder: URL) throws -> URL {
        let file = try Self.read(folder), root = folder.resolvingSymlinksInPath()
        let paths = Self.files(of: root), manager = FileManager.default
        let size = paths.reduce(0) { $0 + (((try? manager.attributesOfItem(atPath: root.appending(path: $1).path))?[.size] as? Int) ?? 0) }
        guard paths.count < Self.mostFiles, size <= Self.largestFolder else { throw SkillProblem.tooLarge }
        let place = free(file.name)
        do {
            _ = try write(file, to: place)
            for path in paths {
                let target = place.appending(path: path)
                try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try manager.copyItem(at: root.appending(path: path), to: target)
            }
        } catch {
            try? manager.removeItem(at: place)
            throw error
        }
        return place
    }

    /// How skills are passed around: a `.zip`, often called `.skill`.
    private static func archive(at url: URL) -> ZipArchive? {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int ?? 0
        guard size <= largestFolder, let data = try? Data(contentsOf: url), data.starts(with: [0x50, 0x4B]) else { return nil }
        return try? ZipArchive(data)
    }

    private static func expand(_ archive: ZipArchive, to folder: URL) throws {
        var room = largestFolder
        for name in archive.names.sorted() where !name.hasSuffix("/") {
            let parts = name.split(separator: "/").map(String.init)
            // A name that climbs out of the folder is not one of a skill.
            guard !name.hasPrefix("/"), !name.contains("\\"), !parts.contains(".."), !parts.contains(where: { $0.hasPrefix(".") || $0 == "__MACOSX" }),
                  let content = try archive.read(name, limit: room) else { continue }
            guard content.isWhole else { throw SkillProblem.tooLarge }
            room -= content.bytes.count
            let place = folder.appending(path: parts.joined(separator: "/"))
            try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.bytes).write(to: place)
        }
    }

    private static func read(_ folder: URL) throws -> SkillFile {
        try SkillFile(contents(of: folder.appending(path: SkillFile.fileName)), folder: folder.lastPathComponent)
    }

    private static func contents(of url: URL) throws -> String {
        guard let values = try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path), values[.type] as? FileAttributeType == .typeRegular
        else { throw SkillProblem.missing }
        guard (values[.size] as? Int ?? 0) <= largestText else { throw SkillProblem.tooLarge }
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else { throw SkillProblem.unreadable }
        return text
    }

    /// Those with a `SKILL.md`. What is inside one of them is of it.
    private static func folders(in root: URL, includingItself: Bool = false) -> [URL] {
        let manager = FileManager.default
        var found: [URL] = [], seen = 0
        func look(_ folder: URL, _ depth: Int) {
            seen += 1
            guard seen <= mostFolders else { return }
            if depth > 0 || includingItself, manager.fileExists(atPath: folder.appending(path: SkillFile.fileName).path) {
                found.append(folder)
                return
            }
            guard depth < deepest, let names = try? manager.contentsOfDirectory(atPath: folder.path) else { return }
            for name in names.sorted() where !ignored.contains(name) {
                var isFolder: ObjCBool = false
                let inside = folder.appending(path: name, directoryHint: .isDirectory)
                if manager.fileExists(atPath: inside.path, isDirectory: &isFolder), isFolder.boolValue { look(inside, depth + 1) }
            }
        }
        look(root, 0)
        return found
    }

    /// What is in its folder besides the `SKILL.md`. Neither links nor hidden files.
    private static func files(of folder: URL) -> [String] {
        let manager = FileManager.default
        var found: [String] = []
        func look(_ path: String, _ depth: Int) {
            guard found.count < mostFiles, let names = try? manager.contentsOfDirectory(atPath: folder.appending(path: path).path) else { return }
            for name in names.sorted() where !name.hasPrefix(".") && !ignored.contains(name) {
                let inside = path.isEmpty ? name : path + "/" + name
                let type = (try? manager.attributesOfItem(atPath: folder.appending(path: inside).path))?[.type] as? FileAttributeType
                if type == .typeDirectory {
                    if depth < deepest { look(inside, depth + 1) }
                } else if type == .typeRegular, inside != SkillFile.fileName {
                    found.append(inside)
                }
            }
        }
        look("", 0)
        return found
    }
}
