import Foundation
import NocthlyCore
import Observation

/// Writes notes one at a time, in the order they were asked for. It outlives the screen, so closing the panel never
/// interrupts a write, and it keeps what could not be written until it can.
@Observable
final class NoteSaver {
    enum Change: Equatable {
        case save(Note)
        case pin(UUID, Bool)
        case link(UUID, LinkedEvent?)
        case delete(UUID)

        var noteID: UUID {
            switch self {
            case .save(let note): note.id
            case .pin(let id, _), .link(let id, _), .delete(let id): id
            }
        }
        var isSave: Bool { if case .save = self { true } else { false } }
    }

    struct Failure: Equatable {
        /// The text that is only in memory.
        var note: Note
        var message: String
    }

    /// Notes with changes waiting or being written.
    private(set) var pending: Set<UUID> = []
    /// Notes whose last version could not be written. Never one that a newer version is about to replace.
    private(set) var failures: [UUID: Failure] = [:]
    /// Grows with every change asked for and every change written. A list read from the repository while this number
    /// changed may be older than the screen.
    @ObservationIgnored private(set) var mark = 0
    /// A pin, an event or a deletion that failed. Failed text is in `failures` instead.
    @ObservationIgnored var onFailure: ((Change, any Error) -> Void)?
    /// A note had changed somewhere else, and that version was kept as another note.
    @ObservationIgnored var onConflict: (() -> Void)?

    @ObservationIgnored private let notes: any NotesRepository
    @ObservationIgnored private var queue: [Change] = []
    @ObservationIgnored private var worker: Task<Void, Never>?
    /// The text each open note is known to have in the repository. A different one came from somewhere else.
    @ObservationIgnored private var known: [UUID: String] = [:]

    init(notes: any NotesRepository) { self.notes = notes }

    /// The text on screen was read from the repository, and what is written next is based on it.
    func startsFrom(_ note: Note) {
        if !pending.contains(note.id), failures[note.id] == nil { known[note.id] = note.body }
    }

    func save(_ note: Note) {
        failures[note.id] = nil
        // A version still waiting is replaced where it is; nobody needs the older one.
        if let last = queue.lastIndex(where: { $0.noteID == note.id }), case .save = queue[last] {
            queue[last] = .save(note)
            mark += 1
        } else {
            add(.save(note))
        }
    }

    func setPinned(_ isPinned: Bool, id: UUID) { add(.pin(id, isPinned)) }

    func link(_ id: UUID, to event: LinkedEvent?) { add(.link(id, event)) }

    func delete(_ id: UUID) {
        queue.removeAll { $0.noteID == id }
        failures[id] = nil
        known[id] = nil
        add(.delete(id))
    }

    func retryFailures() {
        for failure in failures.values { save(failure.note) }
    }

    /// Returns when everything asked for so far was written or failed.
    func finish() async {
        while let worker { await worker.value }
    }

    private func add(_ change: Change) {
        queue.append(change)
        pending.insert(change.noteID)
        mark += 1
        // Not tied to any view: it has to finish after the panel closes.
        if worker == nil { worker = Task { await drain() } }
    }

    private func drain() async {
        while !queue.isEmpty {
            let change = queue.removeFirst()
            do {
                try await write(change)
            } catch {
                if case .save(let note) = change {
                    // A newer version is already waiting, and has all of this one.
                    if !queue.contains(where: { $0.noteID == note.id && $0.isSave }) {
                        failures[note.id] = Failure(note: note, message: error.localizedDescription)
                    }
                } else {
                    onFailure?(change, error)
                }
            }
            mark += 1
            if !queue.contains(where: { $0.noteID == change.noteID }) { pending.remove(change.noteID) }
        }
        worker = nil
    }

    /// The mirror folder, the assistant or a meeting may have changed the note while the person was writing.
    private func keepOtherVersion(than note: Note) async throws {
        guard let expected = known[note.id], let stored = try await notes.note(id: note.id),
              stored.body != expected, stored.body != note.body
        else { return }
        try await notes.save(
            .conflictCopy(
                of: stored.body, updatedAt: stored.updatedAt, meetingID: stored.meetingID, projectID: stored.projectID, event: stored.event
            )
        )
        known[note.id] = stored.body
        onConflict?()
    }

    private func write(_ change: Change) async throws {
        switch change {
        case .save(let note):
            try await keepOtherVersion(than: note)
            try await notes.save(note)
            known[note.id] = note.body
        case .pin(let id, let isPinned):
            guard var note = try await notes.note(id: id), note.isPinned != isPinned else { return }
            note.isPinned = isPinned
            try await notes.save(note)
        case .link(let id, let event):
            try await notes.link(id, to: event)
        case .delete(let id):
            try await notes.delete(id: id)
        }
    }
}
