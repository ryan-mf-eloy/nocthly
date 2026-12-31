import Foundation
import NocthlyCore

/// What is being written to the assistant.
nonisolated struct ComposerDraft: Equatable, Sendable {
    var text = ""
    var images: [AttachedImage] = []
    /// Facts another screen sent along, e.g. the running meeting.
    var notes: [String] = []
    var purpose = ModelPurpose.assistant

    init(text: String = "", images: [AttachedImage] = [], notes: [String] = [], purpose: ModelPurpose = .assistant) {
        self.text = text
        self.images = images
        self.notes = notes
        self.purpose = purpose
    }

    init(_ draft: AssistantDraft) {
        self.init(
            text: draft.text, images: draft.context.images.map { AttachedImage($0) },
            notes: draft.context.notes.filter { !$0.isEmpty }, purpose: draft.context.purpose
        )
    }

    var question: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Notes alone are not a question.
    var canSend: Bool { !question.isEmpty || !images.isEmpty }
    var isEmpty: Bool { !canSend && notes.isEmpty }

    var context: AssistantContext {
        AssistantContext(notes: notes, images: images.map(\.attachment), purpose: purpose)
    }

    /// Keeps what the person had already written.
    mutating func add(_ other: ComposerDraft) {
        let written = [question, other.question].filter { !$0.isEmpty }
        text = written.joined(separator: "\n")
        images += other.images
        notes += other.notes.filter { !notes.contains($0) }
        if other.purpose != .assistant { purpose = other.purpose }
    }

    /// The first line of a note, short enough for a chip.
    static func chipTitle(of note: String) -> String {
        let line = note.split(whereSeparator: \.isNewline).lazy.map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        return line.count > 48 ? line.prefix(47).trimmingCharacters(in: .whitespaces) + "…" : line
    }
}
