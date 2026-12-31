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
        case delete(UUID)

        var noteID: UUID {
            switch self {
            case .save(let note): note.id
            case .pin(let id, _), .delete(let id): id
            }
        }
    }

    struct Failure: Equatable {
        /// The text that is only in memory.
        var note: Note
        var message: String
    }

    /// Notes with changes waiting or being written.
    private(set) var pending: Set<UUID> = []
    /// Notes whose last version could not be written.
    private(set) var failures: [UUID: Failure] = [:]
    /// Grows with every change asked for and every change written. A list read from the repository while this number
    /// changed may be older than the screen.
    @ObservationIgnored private(set) var mark = 0
    /// A pin or a deletion that failed. Failed text is in `failures` instead.
    @ObservationIgnored var onFailure: ((Change, any Error) -> Void)?

    @ObservationIgnored private let notes: any NotesRepository
    @ObservationIgnored private var queue: [Change] = []
    @ObservationIgnored private var worker: Task<Void, Never>?

    init(notes: any NotesRepository) { self.notes = notes }

    func save(_ note: Note) {
        // A version still waiting is replaced where it is; nobody needs the older one.
        if let last = queue.lastIndex(where: { $0.noteID == note.id }), case .save = queue[last] {
            queue[last] = .save(note)
            mark += 1
        } else {
            add(.save(note))
        }
    }

    func setPinned(_ isPinned: Bool, id: UUID) { add(.pin(id, isPinned)) }

    func delete(_ id: UUID) {
        queue.removeAll { $0.noteID == id }
        failures[id] = nil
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
                if case .save = change { failures[change.noteID] = nil }
            } catch {
                if case .save(let note) = change {
                    failures[note.id] = Failure(note: note, message: error.localizedDescription)
                } else {
                    onFailure?(change, error)
                }
            }
            mark += 1
            if !queue.contains(where: { $0.noteID == change.noteID }) { pending.remove(change.noteID) }
        }
        worker = nil
    }

    private func write(_ change: Change) async throws {
        switch change {
        case .save(let note):
            try await notes.save(note)
        case .pin(let id, let isPinned):
            guard var note = try await notes.note(id: id), note.isPinned != isPinned else { return }
            note.isPinned = isPinned
            try await notes.save(note)
        case .delete(let id):
            try await notes.delete(id: id)
        }
    }
}
