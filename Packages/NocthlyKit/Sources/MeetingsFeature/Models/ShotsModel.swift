import Foundation
import NocthlyCore
import Observation

/// The images of one meeting: which ones there are, and which one is being looked at.
@Observable
final class ShotsModel {
    enum Place: Hashable {
        /// A small stack, or wherever the transcript shows them.
        case folded
        case strip
        case full(UUID)
    }

    private(set) var all: [MeetingShot] = []
    private(set) var folder: URL?
    private(set) var place = Place.folded
    @ObservationIgnored private var stored: [MeetingShot] = []
    /// Kept after the deletion too: a meeting that is running repeats what it took.
    @ObservationIgnored private var removed: Set<UUID> = []
    /// Where a full image goes back to.
    @ObservationIgnored private var previous = Place.folded
    @ObservationIgnored private let meetingID: UUID
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let desk: MeetingsDesk
    @ObservationIgnored private let notify: (Notice) -> Void
    /// Called when an image leaves or comes back, so the transcript follows.
    @ObservationIgnored var onChange: (() -> Void)?

    init(meetingID: UUID, services: AppServices, desk: MeetingsDesk, notify: @escaping (Notice) -> Void) {
        self.meetingID = meetingID
        self.services = services
        self.desk = desk
        self.notify = notify
    }

    func receive(_ shots: [MeetingShot]) {
        guard shots != stored else { return }
        stored = shots
        if folder == nil, !shots.isEmpty { folder = try? services.meetings.folder(for: meetingID) }
        arrange()
    }

    private func arrange() {
        all = stored.filter { !removed.contains($0.id) }.sorted { $0.time < $1.time }
        if all.isEmpty { place = .folded }
    }

    // MARK: Looking

    var current: MeetingShot? {
        guard case .full(let id) = place else { return nil }
        return all.first { $0.id == id }
    }

    var position: Int? { current.flatMap { shot in all.firstIndex { $0.id == shot.id } } }

    func unfold() { if !all.isEmpty { place = .strip } }
    func fold() { place = .folded }

    func show(_ id: UUID) {
        if case .full = place {} else { previous = place }
        place = .full(id)
    }

    func move(by step: Int) {
        guard let position, all.indices.contains(position + step) else { return }
        place = .full(all[position + step].id)
    }

    /// One step: from the image to the strip, from the strip to the stack.
    /// - Returns: `false` when there was nothing to close.
    @discardableResult
    func stepBack() -> Bool {
        switch place {
        case .folded: return false
        case .strip: place = .folded
        case .full: place = previous
        }
        return true
    }

    // MARK: Removing

    /// Hides the image at once and deletes its file when the chance to undo is gone.
    func remove(_ id: UUID) {
        guard let index = all.firstIndex(where: { $0.id == id }), removed.insert(id).inserted else { return }
        if case .full(id) = place {
            let neighbour = all.indices.contains(index + 1) ? index + 1 : index - 1
            place = all.indices.contains(neighbour) ? .full(all[neighbour].id) : previous
        }
        arrange()
        onChange?()
        notify(.undoable(L("Imagem apagada", "Image deleted"), symbol: "trash", undo: { [weak self] in self?.putBack(id) }) { [self] in delete(id) })
    }

    private func putBack(_ id: UUID) {
        removed.remove(id)
        arrange()
        onChange?()
    }

    private func delete(_ id: UUID) {
        guard removed.contains(id) else { return }
        desk.carryOut { [self] in
            do {
                try await services.meetings.deleteShot(id: id, from: meetingID)
            } catch {
                putBack(id)
                notify(.failure(error.localizedDescription))
            }
        }
    }

    // MARK: Taking it elsewhere

    func copy(_ shot: MeetingShot) {
        guard let url = shot.url(in: folder) else { return }
        Task {
            guard let data = await ShotFile.read(url) else { return }
            services.system.copyImageToClipboard(data)
            notify(.done(L("Imagem copiada", "Image copied")))
        }
    }

    func reveal(_ shot: MeetingShot) {
        if let url = shot.url(in: folder) { services.system.revealInFinder(url) }
    }
}

extension MeetingShot {
    /// The name comes from the database, so it is not allowed to leave the folder.
    func url(in folder: URL?) -> URL? {
        folder?.appending(path: URL(fileURLWithPath: fileName).lastPathComponent)
    }
}

nonisolated enum ShotFile {
    /// Away from the main actor: these images have a few megabytes.
    @concurrent
    static func read(_ url: URL) async -> Data? { try? Data(contentsOf: url) }
}
