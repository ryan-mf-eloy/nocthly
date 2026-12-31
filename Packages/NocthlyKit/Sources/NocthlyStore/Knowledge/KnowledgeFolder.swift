import Foundation
import NocthlyCore

/// How much of what the person gives is read. More than this is not something to look things up in.
struct KnowledgeLimits: Sendable {
    var files = 1_000
    var bytesPerFile = 100_000_000
    var bytes = 1_000_000_000
    var charactersPerFile = 1_000_000
    /// Long documents and recordings take a while.
    var timePerFile = Duration.seconds(600)
    var passages = 20_000
    /// Things looked at to find the files.
    var entries = 50_000
    var depth = 16
}

/// A document of a source, as it is on the disk now.
struct KnowledgeFile: Hashable, Sendable {
    var url: URL
    /// From the folder of the source. Empty for a source that is one file.
    var path: String
    var modifiedAt: Date?
    var byteCount: Int
}

/// Finds the documents of a folder. Links are not followed, so nothing outside of it is ever read.
enum KnowledgeFolder {
    struct Contents: Sendable {
        /// The last changed first: they are the ones that matter when there are too many.
        var files: [KnowledgeFile] = []
        /// What is a document and does not fit.
        var skipped = 0
    }

    static func contents(of root: URL, limits: KnowledgeLimits) throws -> Contents {
        var found: [KnowledgeFile] = [], closed = 0, entries = 0
        var folders = [(url: root, path: "", depth: 0)]
        while let folder = folders.popLast() {
            let names: [String]
            do {
                names = try FileManager.default.contentsOfDirectory(atPath: folder.url.path)
            } catch {
                if folder.depth == 0 { throw error }
                closed += 1
                continue
            }
            for name in names.sorted() where !name.hasPrefix(".") {
                entries += 1
                guard entries <= limits.entries else { break }
                let url = folder.url.appending(path: name), path = folder.path + name
                guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { continue }
                switch attributes[.type] as? FileAttributeType {
                case .typeDirectory:
                    if folder.depth < limits.depth, !isClosed(url) { folders.append((url, path + "/", folder.depth + 1)) }
                case .typeRegular:
                    if !ignored.contains(url.pathExtension.lowercased()), !isHidden(url) { found.append(KnowledgeFile(url, path: path, attributes)) }
                default: continue
                }
            }
        }
        found.sort { ($0.modifiedAt ?? .distantPast, $1.path) > ($1.modifiedAt ?? .distantPast, $0.path) }
        var contents = Contents(skipped: closed), bytes = 0
        for file in found {
            guard contents.files.count < limits.files, file.byteCount <= limits.bytesPerFile, bytes + file.byteCount <= limits.bytes else {
                contents.skipped += 1
                continue
            }
            bytes += file.byteCount
            contents.files.append(file)
        }
        return contents
    }

    static func file(at url: URL) throws -> KnowledgeFile {
        KnowledgeFile(url, path: "", try FileManager.default.attributesOfItem(atPath: url.path))
    }

    /// A folder that is one thing to the person, or that no person writes in.
    private static func isClosed(_ url: URL) -> Bool {
        if packages.contains(url.pathExtension.lowercased()) || generated.contains(url.lastPathComponent) { return true }
        #if canImport(Darwin)
        let values = try? url.resourceValues(forKeys: [.isPackageKey, .isHiddenKey])
        return values?.isPackage == true || values?.isHidden == true
        #else
        return false
        #endif
    }

    private static func isHidden(_ url: URL) -> Bool {
        #if canImport(Darwin)
        (try? url.resourceValues(forKeys: [.isHiddenKey]))?.isHidden == true
        #else
        false
        #endif
    }

    private static let packages: Set<String> = [
        "app", "appex", "bundle", "framework", "xcframework", "plugin", "kext", "xcodeproj", "xcworkspace", "playground", "photoslibrary",
        "musiclibrary", "tvlibrary", "imovielibrary", "fcpbundle", "logicx", "band", "sparsebundle", "dsym", "lproj",
    ]
    private static let generated: Set<String> = ["node_modules", "DerivedData", "__pycache__", "Pods", "Carthage"]
    /// Pictures, sound, programs and archives, which have no text to look up, and what only holds secrets.
    private static let ignored: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "gif", "tif", "tiff", "webp", "bmp", "ico", "icns", "svg", "psd", "ai", "eps", "raw", "cr2", "nef", "dng",
        "mp3", "m4a", "wav", "aif", "aiff", "caf", "flac", "ogg", "aac", "mid", "mp4", "mov", "m4v", "avi", "mkv", "webm",
        "zip", "gz", "tgz", "bz2", "xz", "7z", "rar", "tar", "dmg", "iso", "pkg", "jar", "o", "a", "so", "dylib", "dll", "exe", "class", "pyc", "wasm", "bin", "dat",
        "ttf", "otf", "woff", "woff2", "ttc", "sqlite", "db", "sqlite3", "glb", "usdz", "obj", "stl", "fig", "sketch",
        "pem", "p12", "pfx", "p8", "cer", "crt", "der", "kdbx", "keychain", "keystore", "jks", "gpg", "asc", "ovpn", "mobileprovision",
    ]
}

private extension KnowledgeFile {
    init(_ url: URL, path: String, _ attributes: [FileAttributeKey: Any]) {
        self.init(url: url, path: path, modifiedAt: attributes[.modificationDate] as? Date, byteCount: (attributes[.size] as? NSNumber)?.intValue ?? 0)
    }
}

extension KnowledgeSource.Problem {
    init(_ error: any Error) {
        self = switch error {
        case let problem as Self: problem
        case FolderAccess.Problem.missing: .missing
        case FolderAccess.Problem.notResponding: .notResponding
        case FileReadingError.unsupported: .unsupported
        case FileReadingError.locked: .locked
        case FileReadingError.tooLarge: .tooLarge
        case FileReadingError.empty: .empty
        case let error as CocoaError where [.fileReadNoSuchFile, .fileNoSuchFile].contains(error.code): .missing
        case let error as CocoaError where error.code == .fileReadNoPermission: .notAllowed
        case let error as CocoaError where error.code == .fileReadTooLarge: .tooLarge
        case let error as POSIXError where [.EPERM, .EACCES].contains(error.code): .notAllowed
        case let error as POSIXError where error.code == .ENOENT: .missing
        default: .unreadable
        }
    }
}
