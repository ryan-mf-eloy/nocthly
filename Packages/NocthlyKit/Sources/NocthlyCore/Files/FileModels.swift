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

    /// "1,2 MB".
    public static func size(_ bytes: Int) -> String { Int64(bytes).formatted(.byteCount(style: .file).locale(AppLanguage.current.locale)) }

    /// How much there is of it, for the person: its length where it has one, and otherwise its size.
    public var measure: String {
        if let duration, duration > 0 {
            let seconds = Int(duration.rounded())
            let time = Duration.seconds(seconds)
            return time.formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
        }
        return switch (kind, pageCount) {
        case (.slides, 1?): L("1 slide", "1 slide")
        case (.slides, let count?) where count > 1: L("\(count) slides", "\(count) slides")
        case (.document, 1?): L("1 página", "1 page")
        case (.document, let count?) where count > 1: L("\(count) páginas", "\(count) pages")
        case (.sheet, let count?) where count > 1: L("\(count) abas", "\(count) sheets")
        default: byteCount > 0 ? Self.size(byteCount) : ""
        }
    }
}

/// What was read from a file, for who cannot open the file itself. Untrusted: whoever wrote the file wrote this.
public struct FileContent: Codable, Hashable, Sendable {
    /// Markdown where the file has headings and tables. A heading of its own begins each "## Page 3", "## Slide 3: Title" and
    /// "## Sheet: Name", and lines of a recording begin with their time, "[12:05]".
    public var text: String
    /// Frames of a video, pages that are only a picture, or the image itself, small enough for every service.
    public var images: [ImageAttachment]
    /// There was more than the limits let through, or part of it could not be read.
    public var isPartial: Bool
    /// What is missing did not come for a reason that may pass, such as a language that is still to be downloaded.
    public var mayGetBetter: Bool

    public init(text: String, images: [ImageAttachment] = [], isPartial: Bool = false, mayGetBetter: Bool = false) {
        self.text = text
        self.images = images
        self.isPartial = isPartial
        self.mayGetBetter = mayGetBetter
    }

    /// The most pixels of a picture that is opened. A small file can say it has more than the memory holds.
    public static let mostPixels = 300_000_000
}

public enum FileReadingError: Error, Hashable, Sendable {
    /// Nothing here opens this kind of file.
    case unsupported
    /// Only the app that made it opens it, and that app can export a PDF.
    case needsExport
    case folder
    /// It has a password.
    case locked
    case tooLarge(limit: Int)
    /// There is nothing to read in it.
    case empty
    case damaged
    /// It is no longer where it was.
    case missing
    /// Reading it took longer than anybody would wait.
    case tooSlow
}

extension FileReadingError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unsupported: L("Este tipo de arquivo não abre aqui", "This kind of file does not open here")
        case .needsExport: L("Exporte como PDF para anexar", "Export it as a PDF to attach it")
        case .folder: L("Pastas não. Escolha os arquivos dentro dela", "Not folders. Choose the files inside it")
        case .locked: L("Tem senha. Salve uma cópia sem senha", "It has a password. Save a copy without one")
        case .tooLarge(let limit): L("Passa de \(FileAttachment.size(limit))", "Larger than \(FileAttachment.size(limit))")
        case .empty: L("Não há nada para ler nele", "There is nothing to read in it")
        case .damaged: L("O arquivo não abriu. Pode estar danificado", "It did not open. It may be damaged")
        case .missing: L("O arquivo não está mais aqui", "The file is no longer here")
        case .tooSlow: L("Demorou demais para ler", "It took too long to read")
        }
    }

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

extension AttachmentsRepository {
    /// What is in the file, read now if nobody read it before.
    public func content(of file: FileAttachment, reading reader: any FileReading) async throws -> FileContent {
        if let known = try? await content(of: file.id) { return known }
        guard let url = await url(for: file.id) else { throw FileReadingError.missing }
        let content = try await reader.read(url)
        // Only saves the next reading.
        if !content.mayGetBetter { try? await save(content, of: file.id) }
        return content
    }
}

/// Something said in a recording, and when, in seconds from its start.
public struct SpokenLine: Hashable, Sendable {
    public var start: TimeInterval
    public var text: String

    public init(start: TimeInterval, text: String) {
        self.start = start
        self.text = text
    }
}

/// Writes down what is said in an audio or video file, on this Mac.
public protocol SpeechReading: Sendable {
    /// - Parameters:
    ///   - limit: how much of the recording to listen to, in seconds from its start.
    ///   - onLine: called in order, so that what was heard before a failure is not lost.
    func listen(to recording: URL, upTo limit: TimeInterval, onLine: @escaping @Sendable (SpokenLine) -> Void) async throws
}
