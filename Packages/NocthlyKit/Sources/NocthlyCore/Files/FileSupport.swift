import Foundation

/// What the models of a service do with files: the ones they open themselves, and how much text they get of the others.
///
/// From the services' own pages, end of 2026. Everything travels inside the question, so nothing stays on their servers.
public struct FileSupport: Hashable, Sendable {
    /// MIME types that go whole.
    public var originals: Set<String> = []
    /// Limits of one question, for all of its files together. Below what the services take, since each page and each second
    /// is paid for, and the whole file travels again with every step of the answer.
    public var maxPages = 100
    public var maxDocumentBytes = 45_000_000
    public var maxMediaBytes = 70_000_000
    public var maxAudio: TimeInterval = 2 * 3600
    public var maxVideo: TimeInterval = 45 * 60
    /// Characters of all files that go as text.
    public var maxText: Int

    public init(maxText: Int) { self.maxText = maxText }

    public static func of(_ backend: BackendID) -> FileSupport {
        switch backend {
        // 128 MB for a request, and 100 pages where the model reads less than a million tokens.
        case .anthropicAPI: whole(["application/pdf"])
        // 50 MB for all the files of a request.
        case .openAIAPI: whole(["application/pdf"])
        // 50 MB for a PDF of up to 1,000 pages, 100 MB for everything.
        case .geminiAPI: whole(["application/pdf"] + geminiMedia, pages: 500)
        // Their documented input is text and images.
        case .claudeCLI, .codexCLI, .antigravityCLI: FileSupport(maxText: 200_000)
        // About four thousand tokens for everything.
        case .appleOnDevice: FileSupport(maxText: 5_000)
        }
    }

    /// How much of one question the file takes when it goes whole, up to 1. `nil` when it goes as text.
    public func share(of file: FileAttachment) -> Double? {
        guard originals.contains(file.mimeType) else { return nil }
        let share = switch file.kind {
        case .audio, .video:
            max(Double(file.byteCount) / Double(maxMediaBytes), (file.duration ?? 0) / (file.kind == .audio ? maxAudio : maxVideo))
        default:
            max(Double(file.byteCount) / Double(maxDocumentBytes), Double(file.pageCount ?? 1) / Double(maxPages))
        }
        return share <= 1 ? share : nil
    }

    /// Which files of one question go whole. The first ones come first, and what no longer fits goes as text.
    public func whole(_ files: [FileAttachment]) -> Set<UUID> {
        var left = 1.0
        return Set(files.filter { file in
            guard let share = share(of: file), share <= left else { return false }
            left -= share
            return true
        }.map(\.id))
    }

    private static let geminiMedia = [
        "audio/wav", "audio/mpeg", "audio/aiff", "audio/aac", "audio/ogg", "audio/flac", "audio/m4a", "audio/opus",
        "video/mp4", "video/mpeg", "video/mov", "video/avi", "video/webm", "video/wmv", "video/3gpp",
    ]

    private static func whole(_ types: [String], pages: Int = 100) -> FileSupport {
        var support = FileSupport(maxText: 400_000)
        support.originals = Set(types)
        support.maxPages = pages
        return support
    }
}
