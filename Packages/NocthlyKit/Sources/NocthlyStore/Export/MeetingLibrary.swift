import Foundation
import NocthlyCore

/// The folder of all meetings in one general folder. The ones of a project are together in a folder with its name; the
/// others are beside those folders.
///
/// What the person does there is followed and never undone: a folder they renamed or took elsewhere in here goes on from
/// there. When the manifest and the disk do not agree, also because the app died between one and the other, a meeting is
/// recognised by what is inside its folder.
///
/// Everything here can block for as long as the drive does.
struct MeetingLibrary: Sendable {
    typealias Entry = ExportManifest.Entry
    typealias ProjectFolder = ExportManifest.ProjectFolder

    struct Project: Hashable, Sendable {
        var id: String
        var name: String
    }

    let root: URL
    private(set) var meetings: [String: Entry]
    private(set) var projects: [String: ProjectFolder]
    /// Where each meeting is, by its id. Only read once something is not where it was, and only once, because it takes a
    /// look inside every folder.
    private var places: [String: String]?

    init(root: URL, manifest: ExportManifest) {
        self.root = root
        meetings = manifest.meetings.filter { $0.value.root == root.path }
        projects = manifest.projects[root.path] ?? [:]
    }

    // MARK: Projects

    /// Gives the folders of the projects the names of now, and finds the ones the person renamed.
    /// - Parameter names: of every project, by its id.
    mutating func follow(_ names: [String: String]) throws {
        guard try isHere() else {
            projects = [:]
            return
        }
        for (id, known) in projects.sorted(by: { $0.key < $1.key }) {
            guard var folder = located(known, of: id, called: names[id]) else {
                // Deleted by the person.
                projects[id] = nil
                continue
            }
            if let name = names[id] { rename(&folder, to: Self.baseName(for: name)) }
            keep(folder, for: id)
        }
    }

    /// Takes away the folders the app made for projects that have nothing in them now, and forgets those of projects that
    /// no longer exist.
    mutating func tidy(_ names: [String: String]) {
        guard FolderAccess.isFolder(root) else { return }
        let used = Set(meetings.values.compactMap(\.project))
        for (id, folder) in projects {
            if let made = folder.made, SafeFile.number(of: url(folder.name)) == made { SafeFile.removeIfEmpty(url(folder.name)) }
            if !FolderAccess.isFolder(url(folder.name)) || (names[id] == nil && !used.contains(id)) { projects[id] = nil }
        }
    }

    /// Shorter than the name of a meeting, whose path it is in.
    static func baseName(for project: String) -> String {
        let name = MirrorFileName.safe(project, maximumBytes: 100)
        return name.isEmpty ? L("Projeto", "Project") : name
    }

    /// The name of the folder of a project, made when there is none.
    private mutating func folder(for project: Project) throws -> String {
        if let known = projects[project.id].flatMap({ located($0, of: project.id, called: project.name) }) {
            keep(known, for: project.id)
            return known.name
        }
        let baseName = Self.baseName(for: project.name)
        return try make(baseName, baseName: baseName, for: project.id)
    }

    private func located(_ known: ProjectFolder, of id: String, called name: String?) -> ProjectFolder? {
        guard !FolderAccess.isFolder(url(known.name)) else { return known }
        let ids = Set(meetings.filter { $0.value.group == known.name }.keys)
        guard !ids.isEmpty, let place = groups().first(where: { !isTaken($0, besides: id) && holds(ids, in: $0) }) else { return nil }
        // The app may have died right after renaming it.
        return ProjectFolder(name: place, baseName: Self.origin(of: place, among: [name.map(Self.baseName(for:)), known.baseName]), made: known.made)
    }

    private func holds(_ ids: Set<String>, in group: String) -> Bool {
        let names = contents(of: group), known = Set(ids.compactMap { meetings[$0]?.name })
        // Each look reads a file, so the names of before go first.
        return (names.filter(known.contains) + names.filter { !known.contains($0) }).contains { name in
            MeetingFolder.id(in: url("\(group)/\(name)")).map(ids.contains) ?? false
        }
    }

    private func rename(_ folder: inout ProjectFolder, to baseName: String) {
        guard folder.isOutdated(for: baseName),
              let name = MirrorFileName.numbered(baseName).first(where: { !SafeFile.exists(url($0)) && !isTaken($0) }),
              (try? FileManager.default.moveItem(at: url(folder.name), to: url(name))) != nil
        else { return }
        folder.name = name
        folder.baseName = baseName
    }

    /// The meetings in it go along.
    private mutating func keep(_ folder: ProjectFolder, for project: String) {
        guard let old = projects.updateValue(folder, forKey: project)?.name, old != folder.name else { return }
        for (id, entry) in meetings where entry.group == old { meetings[id]?.folder = "\(folder.name)/\(entry.name)" }
    }

    /// The folder with this name, if the person has one, or a new one.
    /// - Parameter baseName: what a new one keeps as the name the app gave it.
    private mutating func make(_ name: String, baseName: String, for project: String?) throws -> String {
        var folder = ProjectFolder(name: name, baseName: "")
        if !FolderAccess.isFolder(url(name)) || isTaken(name, besides: project) || MeetingFolder.id(in: url(name)) != nil {
            guard let free = MirrorFileName.numbered(name).first(where: { !SafeFile.exists(url($0)) && !isTaken($0, besides: project) })
            else { throw CocoaError(.fileWriteUnknown) }
            try FileManager.default.createDirectory(at: url(free), withIntermediateDirectories: false)
            folder = ProjectFolder(name: free, baseName: baseName, made: SafeFile.number(of: url(free)))
        }
        if let project { projects[project] = folder }
        return folder.name
    }

    /// Whether it is where another project or meeting is, or was: one the person deleted can still be written again.
    /// Most disks take "acme" and "Acme" for the same.
    /// - Parameter id: the project or meeting that is asking.
    private func isTaken(_ folder: String, besides id: String? = nil) -> Bool {
        let folder = folder.lowercased()
        return projects.contains { $0.key != id && $0.value.name.lowercased() == folder }
            || meetings.contains { $0.key != id && $0.value.folder.lowercased() == folder }
    }

    // MARK: Meetings

    /// Takes the folder of a meeting to its project. One the person deleted does not come back for this.
    mutating func file(_ id: String, with project: Project?) throws {
        if try isHere(), let entry = try settled(id, baseName: nil, with: project) { meetings[id] = entry } else { meetings[id]?.project = project?.id }
    }

    /// Writes a meeting in its folder, made when there is none.
    mutating func write(_ meeting: MeetingFolder, with project: Project?, stamp: String) throws {
        try FolderAccess.prepare(root)
        let id = meeting.record.meeting.id.uuidString, baseName = MeetingFolder.baseName(for: meeting.record.meeting)
        if meetings[id] == nil { meetings[id] = recognised(id, with: project, baseName: baseName) }
        var entry: Entry
        // The content is right in any place and under any name, so one that could not change is no reason to stop.
        if let known = (try? settled(id, baseName: baseName, with: project)) ?? found(id, baseName: baseName) {
            entry = known
            rename(&entry, of: id, to: baseName)
        } else {
            let group = try project.map { try folder(for: $0) } ?? ""
            entry = Entry(root: root.path, folder: try free(baseName, in: group, for: id), baseName: baseName, project: project?.id)
            try FileManager.default.createDirectory(at: entry.url, withIntermediateDirectories: false)
        }
        // Also what was written before something went wrong.
        defer { meetings[id] = entry }
        try meeting.write(&entry)
        entry.stamp = stamp
    }

    /// The meeting after taking it to its project, if that changed. `nil` when its folder is not here.
    private mutating func settled(_ id: String, baseName: String?, with project: Project?) throws -> Entry? {
        guard var entry = found(id, baseName: baseName) else { return nil }
        guard entry.project != project?.id else { return entry }
        let group = try project.map { try folder(for: $0) } ?? ""
        if entry.group.lowercased() != group.lowercased() {
            let folder = try free(entry.baseName.isEmpty ? entry.name : entry.baseName, in: group, for: id)
            try FileManager.default.moveItem(at: entry.url, to: url(folder))
            entry.folder = folder
        }
        entry.project = project?.id
        return entry
    }

    private func rename(_ entry: inout Entry, of id: String, to baseName: String) {
        guard !entry.baseName.isEmpty, baseName.lowercased() != entry.baseName.lowercased(),
              let folder = try? free(baseName, in: entry.group, for: id),
              (try? FileManager.default.moveItem(at: entry.url, to: url(folder))) != nil
        else { return }
        entry.folder = folder
        entry.baseName = baseName
    }

    private func free(_ name: String, in group: String, for id: String) throws -> String {
        let folder = MirrorFileName.numbered(name).lazy.map { Self.path($0, in: group) }.first { !SafeFile.exists(url($0)) && !isTaken($0, besides: id) }
        guard let folder else { throw CocoaError(.fileWriteUnknown) }
        return folder
    }

    // MARK: From another place

    /// Finds the meeting, since the person may have renamed its folder.
    mutating func locate(_ id: String) {
        if let entry = found(id, baseName: nil) { meetings[id] = entry }
    }

    /// The project whose folder the meeting is in.
    func project(around entry: Entry) -> (id: String, folder: ProjectFolder)? {
        projects.first { $0.value.name == entry.group }.map { (id: $0.key, folder: $0.value) }
    }

    mutating func forget(_ id: String) { meetings[id] = nil }

    /// Copies a meeting from another folder of all meetings. What the person changed in one of the files goes along.
    /// - Parameter project: the one whose folder it is in there.
    mutating func take(_ id: String, _ entry: Entry, of project: (id: String, folder: ProjectFolder)?) throws {
        var copy = entry
        copy.root = root.path
        copy.files = [:]
        // One the person deleted does not come back.
        if FolderAccess.isFolder(entry.url) {
            try FolderAccess.prepare(root)
            copy.folder = try free(entry.name, in: group(like: entry.group, of: project), for: id)
            try FileManager.default.createDirectory(at: copy.url, withIntermediateDirectories: false)
            for (role, file) in entry.files {
                let source = entry.url.appending(path: file.name)
                guard SafeFile.exists(source) else { continue }
                copy.files[role] = .init(name: try SafeFile.copy(source, to: copy.url), fingerprint: file.fingerprint)
            }
        }
        meetings[id] = copy
    }

    private mutating func group(like group: String, of project: (id: String, folder: ProjectFolder)?) throws -> String {
        guard !group.isEmpty else { return "" }
        guard let project else { return try make(group, baseName: "", for: nil) }
        if let known = projects[project.id].flatMap({ located($0, of: project.id, called: nil) }) {
            keep(known, for: project.id)
            return known.name
        }
        let baseName = project.folder.baseName
        return try make(baseName.isEmpty ? group : baseName, baseName: baseName, for: project.id)
    }

    // MARK: Finding

    /// - Parameter baseName: the name it would have now, which the app may have given it right before it died.
    private mutating func found(_ id: String, baseName: String?) -> Entry? {
        guard var entry = meetings[id], !FolderAccess.isFolder(entry.url) else { return meetings[id] }
        guard let folder = place(of: id, called: entry.name) else { return nil }
        entry.folder = folder
        entry.baseName = Self.origin(of: entry.name, among: [baseName, entry.baseName])
        return entry
    }

    private mutating func place(of id: String, called name: String) -> String? {
        let likely = ([""] + groups()).map { Self.path(name, in: $0) }.first { MeetingFolder.id(in: url($0)) == id }
        if let likely { return likely }
        if places == nil { places = allPlaces() }
        // It may be somewhere else since then.
        return places?[id].flatMap { MeetingFolder.id(in: url($0)) == id ? $0 : nil }
    }

    private func allPlaces() -> [String: String] {
        var places: [String: String] = [:]
        func look(at folder: String) -> Bool {
            guard let id = MeetingFolder.id(in: url(folder)) else { return false }
            if places[id] == nil { places[id] = folder }
            return true
        }
        for name in contents(of: "") where !look(at: name) {
            for child in contents(of: name) { _ = look(at: Self.path(child, in: name)) }
        }
        return places
    }

    /// A folder written before the manifest was lost. The day narrows the search, since nothing says that there is one.
    private mutating func recognised(_ id: String, with project: Project?, baseName: String) -> Entry? {
        let day = String(baseName.prefix(10))
        for group in [""] + groups() {
            guard let name = contents(of: group).first(where: { $0.hasPrefix(day) && MeetingFolder.id(in: url(Self.path($0, in: group))) == id })
            else { continue }
            var entry = Entry(root: root.path, folder: Self.path(name, in: group), baseName: Self.origin(of: name, among: [baseName]))
            guard !group.isEmpty else { return entry }
            // The folder it is in is the one of its project, unless it is known to be of another.
            entry.project = self.project(around: entry)?.id ?? project?.id
            if let project, entry.project == project.id, projects[project.id] == nil {
                let given = Self.baseName(for: project.name), origin = Self.origin(of: group, among: [given])
                // The person may also have taken only this meeting there.
                if !origin.isEmpty || !FolderAccess.isFolder(url(given)) {
                    projects[project.id] = ProjectFolder(name: group, baseName: origin)
                }
            }
            return entry
        }
        return nil
    }

    /// The folders in here that can have meetings: of the projects, and any the person made.
    private func groups() -> [String] {
        let known = Set(projects.values.map(\.name))
        return contents(of: "").filter { name in
            // Hundreds of meetings can be here too, and nearly all still have the name the app gave them.
            (known.contains(name) || name.prefixMatch(of: #/\d{4}-\d{2}-\d{2} /#) == nil)
                && FolderAccess.isFolder(url(name)) && MeetingFolder.id(in: url(name)) == nil
        }
    }

    private func contents(of group: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: url(group).path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
    }

    /// The one of these names that the app made this one of. Empty when it is none of them, so the person's.
    private static func origin(of name: String, among baseNames: [String?]) -> String {
        baseNames.compactMap(\.self).first { !$0.isEmpty && MirrorFileName.isDerived(name, from: $0) } ?? ""
    }

    /// Not when the person deleted it. Nothing can be said of one whose drive is away.
    private func isHere() throws -> Bool {
        if FolderAccess.isFolder(root) { return true }
        guard !FolderAccess.isAway(root) else { throw FolderAccess.Problem.missing(path: root.path) }
        return false
    }

    private static func path(_ name: String, in group: String) -> String { group.isEmpty ? name : "\(group)/\(name)" }
    private func url(_ folder: String) -> URL { folder.isEmpty ? root : root.appending(path: folder, directoryHint: .isDirectory) }
}
