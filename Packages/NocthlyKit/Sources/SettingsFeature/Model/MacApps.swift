import AppKit
import NocthlyCore

/// An app of this Mac.
nonisolated struct MacApp: Hashable, Identifiable, Sendable {
    /// Bundle identifier.
    let id: String
    var name: String
    var isOpen = false
}

/// Finds the apps of this Mac, to choose from.
nonisolated enum MacApps {
    private static let folders = [
        URL(filePath: "/Applications", directoryHint: .isDirectory), URL(filePath: "/System/Applications", directoryHint: .isDirectory),
        URL.homeDirectory.appending(path: "Applications", directoryHint: .isDirectory),
    ]
    /// Mostly tools of the system nobody copies from, with the older password manager of macOS among them.
    private static let tools = URL(filePath: "/System/Library/CoreServices/Applications", directoryHint: .isDirectory)

    /// By name, without this one.
    /// - Parameter isNotable: of the tools of the system, only the ones it is true for.
    @concurrent
    static func all(isNotable: @Sendable (String) -> Bool) async -> [MacApp] {
        let open = await open()
        let found = folders.flatMap { apps(in: $0) } + apps(in: tools).filter { isNotable($0.id) }
        return merge(open: open, found: found)
    }

    /// An app that is open and installed counts once. What is open can live anywhere.
    static func merge(open: [MacApp], found: [MacApp], own: String? = Bundle.main.bundleIdentifier) -> [MacApp] {
        var apps: [String: MacApp] = [:]
        for app in open + found where app.id != own && apps[app.id] == nil { apps[app.id] = app }
        return apps.values.sorted { ($0.name.localizedLowercase, $0.id) < ($1.name.localizedLowercase, $1.id) }
    }

    @MainActor
    private static func open() -> [MacApp] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            // The others have no window to copy from.
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier, let name = app.localizedName else { return nil }
            return MacApp(id: id, name: name, isOpen: true)
        }
    }

    /// One app, from its bundle id. When it is no longer installed, the last word of the id is all there is.
    @MainActor
    static func named(_ id: String) -> MacApp {
        let place = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        return MacApp(id: id, name: place.map(name) ?? id.split(separator: ".").last.map(String.init) ?? id)
    }

    /// - Parameter depth: some keep theirs in a folder, as the utilities do.
    static func apps(in folder: URL, depth: Int = 1) -> [MacApp] {
        let contents = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)
        return (contents ?? []).flatMap { url -> [MacApp] in
            if url.pathExtension == "app" {
                guard let id = Bundle(url: url)?.bundleIdentifier else { return [] }
                return [MacApp(id: id, name: name(of: url))]
            }
            guard depth > 0, (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return [] }
            return apps(in: url, depth: depth - 1)
        }
    }

    /// As the Finder says it, in the language of the Mac.
    private static func name(of url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path(percentEncoded: false))
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
