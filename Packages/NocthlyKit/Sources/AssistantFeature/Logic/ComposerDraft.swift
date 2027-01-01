import Foundation
import NocthlyCore

/// A file in the composer, and what is happening to it.
nonisolated struct DraftFile: Hashable, Identifiable, Sendable {
    enum State: Hashable, Sendable {
        /// On its way into the app's folder.
        case adding
        case ready
        /// Being read, for a model that does not open it.
        case reading
        /// It cannot be read, so it is of no use to a model that does not open it.
        case unreadable(String)
        /// It did not get in.
        case refused(String)
    }

    var file: FileAttachment
    var state = State.ready
    /// How many characters were read from it. `nil` while nobody had to.
    var length: Int?
    var isPartial = false
    var id: UUID { file.id }

    /// Whether it goes with the question.
    var goesAlong: Bool { state == .ready || state == .reading }

    var problem: String? {
        switch state {
        case .unreadable(let reason), .refused(let reason): reason
        case .adding, .ready, .reading: nil
        }
    }

    /// What a model that does not open the file gets of it, when that is less than what the person sees in it.
    func note(for support: FileSupport) -> String? {
        if isPartial || length ?? 0 > support.maxText { return L("só o começo", "only the beginning") }
        return switch file.kind {
        case .document where file.mimeType != "text/html", .slides: L("só o texto", "text only")
        case .audio: L("só a fala", "speech only")
        case .video: L("fala e quadros", "speech and stills")
        case .document, .sheet, .text, .image: nil
        }
    }
}

/// What is being written to the assistant.
nonisolated struct ComposerDraft: Equatable, Sendable {
    var text = ""
    var images: [AttachedImage] = []
    var files: [DraftFile] = []
    /// What was chosen with "@". Only those still in the text count.
    var references: [MessageReference] = []
    /// Facts another screen sent along, e.g. the running meeting.
    var notes: [String] = []
    var purpose = ModelPurpose.assistant

    init(
        text: String = "", images: [AttachedImage] = [], files: [DraftFile] = [], references: [MessageReference] = [], notes: [String] = [],
        purpose: ModelPurpose = .assistant
    ) {
        self.text = text
        self.images = images
        self.files = files
        self.references = references
        self.notes = notes
        self.purpose = purpose
    }

    init(_ draft: AssistantDraft) {
        self.init(
            text: draft.text, images: draft.context.images.map { AttachedImage($0) }, files: draft.context.files.map { DraftFile(file: $0) },
            references: draft.context.references, notes: draft.context.notes.filter { !$0.isEmpty }, purpose: draft.context.purpose
        )
    }

    var question: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Notes alone are not a question.
    var canSend: Bool { !question.isEmpty || !images.isEmpty || files.contains(where: \.goesAlong) || isAdding }
    var isEmpty: Bool { !canSend && notes.isEmpty && files.isEmpty }
    var isAdding: Bool { files.contains { $0.state == .adding } }
    /// Pictures only help a model that sees them.
    var hasPictures: Bool { !images.isEmpty || files.contains { $0.file.kind == .image && $0.goesAlong } }

    var mentioned: [MessageReference] {
        let found = Set(MentionText.ranges(of: references.map(\.mention), in: text).map(\.index))
        return references.enumerated().filter { found.contains($0.offset) }.map(\.element)
    }

    /// Takes one that is about to be written. Two things with the same name are told apart by a number.
    /// - Returns: as it goes into the text.
    mutating func mention(_ reference: MessageReference) -> String {
        if let known = references.first(where: { $0.id == reference.id }) { return known.mention }
        var new = reference, number = 2
        while references.contains(where: { $0.name == new.name }) {
            new.name = "\(reference.name) (\(number))"
            number += 1
        }
        references.append(new)
        return new.mention
    }

    var context: AssistantContext {
        AssistantContext(notes: notes, images: images.map(\.attachment), files: files.filter(\.goesAlong).map(\.file), references: mentioned, purpose: purpose)
    }

    /// Keeps what the person had already written.
    mutating func add(_ other: ComposerDraft) {
        let written = [question, other.question].filter { !$0.isEmpty }
        text = written.joined(separator: "\n")
        images += other.images
        files += other.files
        references += other.references.filter { new in !references.contains { $0.id == new.id } }
        notes += other.notes.filter { !notes.contains($0) }
        if other.purpose != .assistant { purpose = other.purpose }
    }

    /// The first line of a note, short enough for a chip.
    static func chipTitle(of note: String) -> String {
        let line = note.split(whereSeparator: \.isNewline).lazy.map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        return line.count > 48 ? line.prefix(47).trimmingCharacters(in: .whitespaces) + "…" : line
    }
}
