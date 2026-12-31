import Foundation

/// A file the person gave to the assistant. A message only carries what is said here: the bytes are in the app's folder.
public struct FileAttachment: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// PDF, Word, RTF, web pages.
        case document
        case sheet, slides
        /// Plain text and code.
        case text
        case image, audio, video
    }

    public var id: UUID
    /// As the person knows it, with its extension.
    public var name: String
    public var kind: Kind
    /// "application/pdf", "audio/mpeg", …
    public var mimeType: String
    public var byteCount: Int
    /// Pages, slides or sheets.
    public var pageCount: Int?
    /// Of audio and video, in seconds.
    public var duration: TimeInterval?

    public init(
        id: UUID = UUID(), name: String, kind: Kind, mimeType: String, byteCount: Int = 0, pageCount: Int? = nil, duration: TimeInterval? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.mimeType = mimeType
        self.byteCount = byteCount
        self.pageCount = pageCount
        self.duration = duration
    }

    /// For a model that only gets to know that there was a file.
    public var mention: String { "[file: \(name)]" }
}

/// What was read from a file, for who cannot open the file itself. Untrusted: whoever wrote the file wrote this.
public struct FileContent: Codable, Hashable, Sendable {
    /// Markdown where the file has headings and tables. Of audio and video, what is said in it.
    public var text: String
    /// Frames of a video, or pages that are only a picture.
    public var images: [ImageAttachment]
    /// There was more than the limits let through, or part of it could not be read.
    public var isPartial: Bool

    public init(text: String, images: [ImageAttachment] = [], isPartial: Bool = false) {
        self.text = text
        self.images = images
        self.isPartial = isPartial
    }
}

public enum FileReadingError: Error, Hashable, Sendable {
    /// Nothing here opens this kind of file.
    case unsupported
    /// It has a password.
    case locked
    case tooLarge(limit: Int)
    /// There is nothing to read in it.
    case empty
    case damaged
}

/// Reads files on this Mac, without the network.
public protocol FileReading: Sendable {
    /// What the file is, by its name and its first bytes, without reading it whole.
    func describe(_ url: URL) async throws -> FileAttachment
    /// Its text. Throws `FileReadingError`.
    func read(_ url: URL) async throws -> FileContent
}

/// The files of the conversations, in the app's folder.
public protocol AttachmentsRepository: Sendable {
    /// Copies the file, so that the original may be moved or deleted. One that no message ever mentions leaves by itself later.
    func add(_ file: FileAttachment, from url: URL) async throws
    /// Where the copy is. `nil` when it is gone.
    func url(for id: UUID) async -> URL?
    /// What was read from it before.
    func content(of id: UUID) async throws -> FileContent?
    func save(_ content: FileContent, of id: UUID) async throws
    func delete(id: UUID) async throws
}
