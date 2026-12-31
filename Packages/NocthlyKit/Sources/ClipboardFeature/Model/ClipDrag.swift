import AppKit
import ImageIO
import NocthlyCore
import UniformTypeIdentifiers

/// What a clip is while it is dragged to another app.
enum ClipDrag {
    /// - Parameters:
    ///   - payload: with the formatting, for text that has some.
    ///   - imageURL: the file of a clip that is an image.
    static func provider(for clip: Clip, payload: ClipPayload?, imageURL: URL?) -> NSItemProvider {
        switch clip.kind {
        case .image:
            return imageURL.flatMap { image(at: $0, of: clip.id) } ?? NSItemProvider()
        case .files:
            return clip.fileURLs.first.map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider()
        case .link:
            guard let url = ClipLink(clip.text).url else { return NSItemProvider(object: clip.text as NSString) }
            let provider = NSItemProvider(object: url as NSURL)
            provider.registerObject(clip.text as NSString, visibility: .all)
            return provider
        case .text, .color:
            guard let parts = payload?.items.first?.representations, !parts.isEmpty else { return NSItemProvider(object: clip.text as NSString) }
            let provider = NSItemProvider()
            for part in parts {
                provider.registerDataRepresentation(forTypeIdentifier: part.type, visibility: .all) { done in
                    done(part.data, nil)
                    return nil
                }
            }
            return provider
        }
    }

    /// An image travels as a file with a name, which every app takes, and as a picture for those that want one.
    private static func image(at url: URL, of id: UUID) -> NSItemProvider? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let name = CGImageSourceGetType(source) as String? else { return nil }
        let type = UTType(name) ?? .png
        guard let copy = copy(of: url, as: type, for: id) else { return nil }
        // Once for each drag, so that what was copied does not stay on the disk in a second place.
        Task {
            try? await Task.sleep(for: .seconds(lifetime + 1), tolerance: .seconds(60))
            clean()
        }
        let provider = NSItemProvider(object: copy as NSURL)
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .all) { done in
            do { done(try Data(contentsOf: url), nil) } catch { done(nil, error) }
            return nil
        }
        return provider
    }

    // MARK: Files made for a drag

    /// Its own: a history that is erased takes everything in it away.
    private static let folder = FileManager.default.temporaryDirectory.appending(path: "nocthly-drag-clips", directoryHint: .isDirectory)
    /// The app that receives a file may take its time to read it.
    private static let lifetime: TimeInterval = 600

    /// The file of the history has no name and is not to be moved away. On the same disk a copy takes no time and no room.
    static func copy(of url: URL, as type: UTType, for id: UUID, in folder: URL = folder) -> URL? {
        let files = FileManager.default
        clean(folder)
        let place = folder.appending(path: "\(id.uuidString)-\(UUID().uuidString)", directoryHint: .isDirectory)
        let copy = place.appending(path: L("Imagem copiada", "Copied image")).appendingPathExtension(for: type)
        do {
            try files.createDirectory(at: place, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try files.copyItem(at: url, to: copy)
            return copy
        } catch { return nil }
    }

    /// Takes away the files of drags that are long over.
    static func clean(_ folder: URL = folder, now: Date = Date()) {
        let files = FileManager.default
        for place in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
            let date = (try? place.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            if now.timeIntervalSince(date) > lifetime { try? files.removeItem(at: place) }
        }
    }

    /// What was deleted from the history is not kept here either.
    /// - Parameter id: `nil` for everything.
    static func forget(_ id: UUID?, in folder: URL = folder) {
        let files = FileManager.default
        for place in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where id.map({ place.lastPathComponent.hasPrefix($0.uuidString) }) ?? true { try? files.removeItem(at: place) }
    }
}
