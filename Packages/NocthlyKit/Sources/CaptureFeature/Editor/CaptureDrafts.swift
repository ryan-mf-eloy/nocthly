import Foundation
import NocthlyCapture

/// The part of a document that ends up in the file. Undo history and selection do not count as changes.
nonisolated struct EditorContent: Hashable, Sendable {
    var annotations: [Annotation] = []
    var crop: CGRect?

    init() {}

    init(_ document: AnnotationDocument) {
        annotations = document.annotations
        crop = document.crop
    }
}

/// Unsaved edits of captures that are not on screen, kept while the app runs: the panel closes with a click
/// outside, and that must not cost anyone their work.
@MainActor
final class CaptureDrafts {
    struct Draft {
        var document: AnnotationDocument
        /// What the file already has.
        var onDisk: EditorContent
        /// The document that the file shows, when it is not the bare image.
        var saved: AnnotationDocument?
        /// The untouched image, when the file no longer has it because changes were saved before.
        var original: AnnotationRenderer?
    }

    static let shared = CaptureDrafts()

    private let limit: Int
    private var drafts: [(id: UUID, draft: Draft)] = []

    init(limit: Int = 20) { self.limit = limit }

    subscript(id: UUID) -> Draft? { drafts.first { $0.id == id }?.draft }

    var ids: Set<UUID> { Set(drafts.map(\.id)) }

    /// The editor in the panel. Its changes become a draft only when it leaves the screen.
    weak var onScreen: AnnotationEditorModel?

    /// Captures with changes that would be lost if the app ended now, outside the windows.
    var unsaved: Set<UUID> {
        guard let onScreen, onScreen.phase == .ready else { return ids }
        return onScreen.isDirty ? ids.union([onScreen.item.id]) : ids.subtracting([onScreen.item.id])
    }

    func contains(_ id: UUID) -> Bool { drafts.contains { $0.id == id } }

    /// Keeps the newest ones when there are too many.
    func keep(_ draft: Draft, for id: UUID) {
        remove(id)
        drafts.append((id, draft))
        if drafts.count > limit { drafts.removeFirst(drafts.count - limit) }
    }

    func remove(_ id: UUID) { drafts.removeAll { $0.id == id } }
}
