import Foundation
import NocthlyCore

/// Opens the files the person gives, on this Mac, and turns each into text and pictures.
///
/// Every file is treated as if somebody wrote it to do harm: sizes, times and results have limits, nothing in it runs,
/// and nothing it points to is opened or asked for.
public final class FileReader: FileReading {
    private struct Reading { var id: UUID, task: Task<FileContent, any Error>, waiting: Int }

    private let speech: (any SpeechReading)?
    /// By path. Two who want the same file at once wait for one reading.
    private let readings = MutexBox<[String: Reading]>([:])
    private let listening = Turns()

    /// - Parameter speech: writes down what is said in recordings. Without it they cannot be read.
    public init(speech: (any SpeechReading)? = nil) { self.speech = speech }

    // MARK: What it is

    /// Longer than it takes: a file of a cloud drive may have to come down first.
    private static let patience = Duration.seconds(120)

    public func describe(_ url: URL) async throws -> FileAttachment {
        try await Pace.within(Self.patience) {
            let file = try Self.file(url)
            var attachment = FileAttachment(name: file.name, kind: file.type.kind, mimeType: file.type.mimeType, byteCount: file.size)
            switch file.type.format {
            case .word:
                var package = try OfficePackage(Data(contentsOf: file.url), pace: Pace())
                attachment.pageCount = WordDocument.pageCount(in: &package)
            case .workbook:
                var package = try OfficePackage(Data(contentsOf: file.url), pace: Pace())
                attachment.pageCount = try Workbook(&package).sheets.count
            case .slides:
                var package = try OfficePackage(Data(contentsOf: file.url), pace: Pace())
                attachment.pageCount = try Presentation(&package).slideParts.count
            case .pdf: attachment.pageCount = try PDFReader.pageCount(of: file.url)
            case .recording: attachment.duration = await RecordingReader.duration(of: file.url)
            case .richText, .oldWord, .webPage, .webArchive, .table, .text, .image: break
            }
            return attachment
        }
    }

    private struct File: Sendable {
        var url: URL
        var name: String
        var size: Int
        var type: FileType
    }

    private static func file(_ url: URL) throws -> File {
        // A link is shown by the name of what it leads to, so that nothing else goes under a harmless name.
        let url = url.resolvingSymlinksInPath()
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { throw FileReadingError.missing }
        let name = String(url.lastPathComponent.precomposedStringWithCanonicalMapping.map { $0.isNewline || $0.unicodeScalars.contains { $0.properties.generalCategory == .control } ? " " : $0 })
        guard attributes[.type] as? FileAttributeType != .typeDirectory else { throw FileType.isPackage(name) ? FileReadingError.needsExport : .folder }
        guard attributes[.type] as? FileAttributeType == .typeRegular else { throw FileReadingError.unsupported }
        let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
        guard size > 0 else { throw FileReadingError.empty }
        let handle: FileHandle
        do { handle = try FileHandle(forReadingFrom: url) } catch { throw FileReadingError.missing }
        defer { try? handle.close() }
        let type = try FileType(name: name, head: try handle.read(upToCount: 4096) ?? Data())
        let limit = type.format == .recording ? ReadingLimits.recording : ReadingLimits.document
        guard size <= limit else { throw FileReadingError.tooLarge(limit: limit) }
        return File(url: url, name: name, size: size, type: type)
    }

    // MARK: What is in it

    public func read(_ url: URL) async throws -> FileContent {
        let key = url.standardizedFileURL.path
        let (id, task) = readings.withLock { readings in
            if var reading = readings[key] {
                reading.waiting += 1
                readings[key] = reading
                return (reading.id, reading.task)
            }
            let task = Task { [speech, listening] in try await Self.content(of: url, speech: speech, listening: listening) }
            let reading = Reading(id: UUID(), task: task, waiting: 1)
            readings[key] = reading
            return (reading.id, task)
        }
        do {
            let content = try await Pace.within(nil) { try await task.value }
            leave(key, id, isOver: true)
            return content
        } catch {
            leave(key, id, isOver: !Task.isCancelled)
            throw error
        }
    }

    /// The last one to give up ends the reading. Who comes after that starts another.
    private func leave(_ key: String, _ id: UUID, isOver: Bool) {
        readings.withLock { readings in
            guard var reading = readings[key], reading.id == id else { return }
            reading.waiting -= 1
            if !isOver, reading.waiting == 0 { reading.task.cancel() }
            readings[key] = isOver || reading.waiting == 0 ? nil : reading
        }
    }

    private static func content(of url: URL, speech: (any SpeechReading)?, listening: Turns) async throws -> FileContent {
        let file = try await Pace.within(patience) { try Self.file(url) }
        guard file.type.format != .recording else {
            return try await RecordingReader.content(of: file.url, kind: file.type.kind, speech: speech, listening: listening)
        }
        let pace = Pace(ReadingLimits.time)
        // The pace ends what this module does. The second limit is for the frameworks, which nobody can interrupt.
        let content = try await Pace.within(ReadingLimits.time + .seconds(30)) { try await Self.content(of: file, pace: pace) }
        guard !content.text.isEmpty || !content.images.isEmpty else { throw FileReadingError.empty }
        return content
    }

    private static func content(of file: File, pace: Pace) async throws -> FileContent {
        switch file.type.format {
        case .pdf: return try await PDFReader.content(of: file.url, pace: pace)
        case .image: return try await PictureReader.content(of: Data(contentsOf: file.url))
        case .word: return try await word(Data(contentsOf: file.url), pace: pace)
        case .workbook:
            var package = try OfficePackage(Data(contentsOf: file.url), pace: pace)
            var workbook = try Workbook(&package)
            return bounded(try workbook.text(in: &package), isPartial: workbook.isPartial)
        case .slides: return try await slides(Data(contentsOf: file.url), pace: pace)
        case .richText, .oldWord: return bounded(try RichTextReader.text(of: Data(contentsOf: file.url), isOldWord: file.type.format == .oldWord))
        case .webArchive:
            guard let html = WebArchive.html(in: try Data(contentsOf: file.url)) else { throw FileReadingError.damaged }
            return bounded(try WebPage.text(html, pace: pace))
        case .webPage, .table, .text:
            let handle = try FileHandle(forReadingFrom: file.url)
            defer { try? handle.close() }
            let text = TextDecoding.text(try handle.read(upToCount: ReadingLimits.text) ?? Data())
            let isPartial = file.size > ReadingLimits.text
            guard file.type.format == .webPage else {
                return bounded(text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .newlines), isPartial: isPartial)
            }
            return bounded(try WebPage.text(text, pace: pace), isPartial: isPartial)
        case .recording: throw FileReadingError.unsupported
        }
    }

    // MARK: Office

    private static func word(_ data: Data, pace: Pace) async throws -> FileContent {
        var package = try OfficePackage(data, pace: pace)
        let document = try WordDocument(&package)
        guard document.text.isEmpty else { return bounded(document.text, isPartial: package.isPartial) }
        var pages = PicturePages(pace: pace)
        for part in document.pictures {
            guard let bytes = try package.bytes(part) else { continue }
            guard await pages.add(Data(bytes), heading: "") else { break }
        }
        return pages.content
    }

    private static func slides(_ data: Data, pace: Pace) async throws -> FileContent {
        var package = try OfficePackage(data, pace: pace)
        let presentation = try Presentation(&package)
        var pages = PicturePages(pace: pace)
        for (index, part) in presentation.slideParts.enumerated() {
            guard let slide = try presentation.slide(part, in: &package) else { continue }
            let heading = "## Slide \(index + 1)" + (slide.title.isEmpty ? "" : ": \(slide.title.split(whereSeparator: \.isWhitespace).joined(separator: " "))")
                + (slide.isHidden ? " (hidden)" : "")
            let notes = slide.notes.isEmpty ? [] : ["Notes: \(slide.notes)"]
            // Slides that a program drew, or somebody scanned, are one picture each.
            if slide.title.isEmpty, slide.blocks.isEmpty, let picture = slide.pictures.first, let bytes = try package.bytes(picture) {
                guard await pages.add(Data(bytes), heading: heading, after: notes) else { break }
            } else {
                guard pages.add(([heading] + slide.blocks + notes).joined(separator: "\n\n")) else { break }
            }
        }
        if package.isPartial { pages.isPartial = true }
        return pages.content
    }

    private static func bounded(_ text: String, isPartial: Bool = false) -> FileContent {
        guard text.utf8.count > ReadingLimits.characters else { return FileContent(text: text, isPartial: isPartial) }
        let start = String(text.prefix(ReadingLimits.characters))
        return FileContent(text: start, isPartial: isPartial || start.utf8.count < text.utf8.count)
    }
}

/// Pages one after the other, some of them only a picture. What a picture says takes its place, and one that says nothing
/// goes as it is.
struct PicturePages {
    let pace: Pace
    var isPartial = false
    private var texts: [String] = []
    private var images: [ImageAttachment] = []
    private var size = 0, looked = 0

    init(pace: Pace) { self.pace = pace }

    var content: FileContent { FileContent(text: texts.joined(separator: "\n\n"), images: images, isPartial: isPartial) }

    /// - Returns: false when no more fits.
    mutating func add(_ text: String) -> Bool {
        guard size < ReadingLimits.characters else {
            isPartial = true
            return false
        }
        if !text.isEmpty { texts.append(text) }
        size += text.utf8.count
        return true
    }

    mutating func add(_ picture: Data, heading: String, after rest: [String] = []) async -> Bool {
        let found = looked < ReadingLimits.picturePages ? await PictureReader.look(at: picture) : nil
        return add(found, heading: heading, after: rest)
    }

    mutating func add(_ found: PictureReader.Found?, heading: String, after rest: [String] = []) -> Bool {
        guard !pace.isOver, !Task.isCancelled, looked < ReadingLimits.picturePages else {
            isPartial = true
            return false
        }
        looked += 1
        var parts = heading.isEmpty ? [] : [heading]
        if let found, !found.text.isEmpty {
            parts.append(found.text)
        } else if let image = found?.image, images.count < ReadingLimits.pictures {
            images.append(image)
            parts.append("[image \(images.count)]")
        } else if found?.image != nil {
            isPartial = true
        }
        return add((parts + rest).joined(separator: "\n\n"))
    }
}
