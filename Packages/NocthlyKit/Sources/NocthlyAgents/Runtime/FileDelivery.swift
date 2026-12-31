import Foundation
import NocthlyCore

/// How the files of a conversation go to a model: whole where it opens them, otherwise as text and pictures, and only by
/// name when there is no room left.
///
/// The newest question comes first in line. What an earlier one got only changes when another file arrives or its own turn
/// ends, so that the start of the conversation reads the same and the provider's cache stays useful.
struct FileDelivery: Sendable {
    struct Piece: Hashable, Sendable {
        /// For the message, with everything the file says marked as untrusted.
        var text: String
        var images: [ImageAttachment] = []
        var isOriginal = false
    }

    private(set) var pieces: [UUID: Piece] = [:]
    /// By id, for `AgentRequest.originals`.
    private(set) var originals: [UUID: Data] = [:]

    /// Every step of an answer sends the whole file again, so a big one only goes with its own question.
    static let keptBytes = 20_000_000
    private static let imageLimit = 24
    /// Less than this of a text says nothing about it.
    private static let shortestPart = 400

    struct Context {
        var backend: BackendID
        var questionID: UUID
        /// The service did not take these whole.
        var refused: Set<UUID> = []
        var reader: any FileReading
        var repository: any AttachmentsRepository
        /// A file is about to be read, which can take a while. `nil` when it was.
        var onReading: (FileAttachment?) -> Void = { _ in }
    }

    init() {}

    /// - Throws: only when it is cancelled. A file that cannot be read says so to the model, and the rest goes on.
    init(_ messages: [ChatMessage], _ context: Context) async throws {
        let support = FileSupport.of(context.backend)
        var share = 1.0, bytes = 0, characters = support.maxText
        var pictures = context.backend.usesSubscription ? CLIPrompt.imageLimit : Self.imageLimit
        for message in messages.reversed() where message.role == .user && !message.files.isEmpty {
            let isCurrent = message.id == context.questionID
            pictures -= message.parts.count { if case .image = $0 { true } else { false } }
            var texts: [(file: FileAttachment, content: FileContent)] = []
            for file in message.files where pieces[file.id] == nil {
                try Task.checkCancellation()
                if !context.refused.contains(file.id), let part = support.share(of: file), part <= share, isCurrent || bytes + file.byteCount <= Self.keptBytes,
                   let url = await context.repository.url(for: file.id), let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
                    share -= part
                    bytes += data.count
                    originals[file.id] = data
                    pieces[file.id] = Piece(text: Self.marked("[This file is attached to this message.]", file), isOriginal: true)
                } else if characters < Self.shortestPart {
                    pieces[file.id] = Piece(text: Self.marked("[Left out to save space. Ask for it to be attached again if it is needed.]", file))
                } else {
                    do {
                        texts.append((file, try await Self.content(of: file, context)))
                    } catch let error where !(error is CancellationError) {
                        pieces[file.id] = Piece(text: Self.marked("[It could not be read: \(error.localizedDescription)]", file))
                    }
                }
            }
            let sees = context.backend != .appleOnDevice
            let shares = Self.shares(of: texts.map { sees && $0.file.kind == .image ? 0 : $0.content.text.count }, in: characters)
            for (index, (file, content)) in texts.enumerated() {
                let images = sees ? Array(content.images.prefix(max(pictures, 0))) : []
                pictures -= images.count
                characters -= shares[index]
                pieces[file.id] = Self.piece(file, content, characters: shares[index], images: images, sees: sees)
            }
        }
    }

    private static func content(of file: FileAttachment, _ context: Context) async throws -> FileContent {
        if let known = try? await context.repository.content(of: file.id) { return known }
        context.onReading(file)
        defer { context.onReading(nil) }
        return try await context.repository.content(of: file, reading: context.reader)
    }

    /// What each of several texts gets: the short ones all of it, and the long ones the same part of what is left.
    static func shares(of lengths: [Int], in total: Int) -> [Int] {
        var shares = lengths, left = total
        for (place, index) in lengths.indices.sorted(by: { lengths[$0] < lengths[$1] }).enumerated() {
            shares[index] = min(lengths[index], left / (lengths.count - place))
            left -= shares[index]
        }
        return shares
    }

    private static func piece(_ file: FileAttachment, _ content: FileContent, characters: Int, images: [ImageAttachment], sees: Bool) -> Piece {
        guard file.kind != .image || !sees else {
            return Piece(text: marked(images.isEmpty ? "[A picture, left out to save space.]" : "[This picture is attached to this message.]", file), images: images)
        }
        var notes: [String] = []
        if characters < content.text.count {
            notes.append("[Only the first \(characters) of its \(content.text.count) characters are here. Say so if the answer may be in the rest.]")
        } else if content.isPartial {
            notes.append("[Part of the file could not be read. Say so if the answer may be there.]")
        }
        if !images.isEmpty { notes.append("[Pictures of this file attached to this message, in the order of the text: \(images.count).]") }
        if images.count < content.images.count { notes.append("[Pictures of it that are not here: \(content.images.count - images.count).]") }
        if content.text.isEmpty, images.isEmpty { notes = ["[It has only pictures, which you cannot see.]"] }
        return Piece(text: ([marked(String(content.text.prefix(characters)), file)] + notes).joined(separator: "\n"), images: images)
    }

    private static func marked(_ text: String, _ file: FileAttachment) -> String { UntrustedText.wrap(text, source: "file: \(file.name)") }
}
