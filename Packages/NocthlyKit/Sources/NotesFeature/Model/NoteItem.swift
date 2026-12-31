import Foundation
import NocthlyCore

/// A note with what the list shows of it, worked out once.
nonisolated struct NoteItem: Hashable, Identifiable, Sendable {
    let note: Note
    let headline: NoteHeadline
    /// The matching text, only in search results.
    let excerpt: String?
    var id: UUID { note.id }

    init(_ note: Note, excerpt: String? = nil) {
        self.note = note
        headline = NoteHeadline(note.body)
        self.excerpt = excerpt
    }

    private init(note: Note, headline: NoteHeadline, excerpt: String?) {
        self.note = note
        self.headline = headline
        self.excerpt = excerpt
    }

    func moved(to project: UUID?) -> NoteItem {
        var note = note
        note.projectID = project
        return NoteItem(note: note, headline: headline, excerpt: excerpt)
    }

    func pinned(_ isPinned: Bool) -> NoteItem {
        var note = note
        note.isPinned = isPinned
        return NoteItem(note: note, headline: headline, excerpt: excerpt)
    }
}

nonisolated extension [NoteItem] {
    /// Pinned first, then by last edit.
    static func inOrder(_ items: some Sequence<NoteItem>) -> [NoteItem] {
        items.sorted { left, right in
            if left.note.isPinned != right.note.isPinned { return left.note.isPinned }
            if left.note.updatedAt != right.note.updatedAt { return left.note.updatedAt > right.note.updatedAt }
            return left.note.createdAt > right.note.createdAt
        }
    }

    /// The same list with a note added or changed, in its new place.
    func placing(_ note: Note) -> [NoteItem] {
        .inOrder(filter { $0.id != note.id } + [NoteItem(note)])
    }

    /// The one that takes the place of `id` when it goes away: the next, or the previous for the last.
    func neighbour(of id: UUID) -> UUID? {
        guard let index = firstIndex(where: { $0.id == id }) else { return first?.id }
        if index + 1 < count { return self[index + 1].id }
        return index > 0 ? self[index - 1].id : nil
    }

    /// The position reached from `id` with an arrow key. It stops at the ends.
    func moving(from id: UUID?, by step: Int) -> UUID? {
        guard !isEmpty else { return nil }
        guard let index = firstIndex(where: { $0.id == id }) else { return step > 0 ? first?.id : last?.id }
        return self[Swift.min(Swift.max(index + step, 0), count - 1)].id
    }

    /// Reads the first lines of many notes away from the main actor, reusing what did not change.
    static func reading(_ notes: [Note], reusing known: [NoteItem]) async -> [NoteItem] {
        let known = Dictionary(known.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return .inOrder(notes.map { note in
            if let item = known[note.id], item.note == note { item } else { NoteItem(note) }
        })
    }
}
