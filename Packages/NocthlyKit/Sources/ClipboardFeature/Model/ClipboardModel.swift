import AppKit
import NocthlyCore
import NocthlyDesign
import Observation

/// What was copied: what is shown, what is chosen and what can be done to it.
@Observable
final class ClipboardModel {
    nonisolated enum Phase: Hashable, Sendable {
        case loading, loaded, failed
    }

    /// What is asked of the repository. The screen loads again whenever it changes.
    struct Request: Hashable {
        var query: String
        var kind: Clip.Kind?
        var limit: Int
    }

    /// The sign on a clip that has just been copied.
    struct Sign: Hashable {
        var id: UUID
        var isPlain: Bool
        /// Copying the same one again starts the sign again.
        var turn: Int
    }

    /// How many clips come at a time.
    static let page = 120
    private static let signTime: Duration = .milliseconds(1_300)
    /// A refusal from before this is no news to anyone.
    private static let refusalAge: TimeInterval = 600

    private(set) var phase: Phase = .loading
    private(set) var plan = ClipPlan()
    /// Grows whenever something changes place, for the animation.
    private(set) var arrangement = 0
    /// The kinds there are, in the order of the filter.
    private(set) var kinds: [Clip.Kind] = []
    /// `nil` until the service says it.
    private(set) var status: ClipboardStatus?
    /// What was just left out, while the screen says so.
    private(set) var refusal: ClipRefusal?
    private(set) var isStarting = false
    private(set) var sign: Sign?
    /// What the sites of the links say about them.
    private(set) var previews: [UUID: LinkPreview] = [:]

    var query = "" { didSet { if query != oldValue { limit = Self.page } } }
    var kind: Clip.Kind? { didSet { if kind != oldValue { limit = Self.page } } }
    private var limit = ClipboardModel.page

    /// Where the arrows are.
    private(set) var selectedID: UUID?
    /// Under the pointer.
    var hoveredID: UUID?
    /// Seen large.
    private(set) var openID: UUID?
    var toast: NToastItem?

    let services: AppServices
    let notch: NotchModel
    let pictures: ClipPictures
    let calendar: Calendar
    /// The clock, which a test or a picture of the screen can stop.
    let now: () -> Date
    private let settings: SettingsStore
    private let memory: RefusalMemory
    private let signTime: Duration

    @ObservationIgnored private var faces: [UUID: (clip: Clip, mayHavePicture: Bool, face: ClipFace)] = [:]
    @ObservationIgnored private var shown: Request?
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var count = 0
    /// The formatting of the clip under the pointer, ready in case it is dragged.
    @ObservationIgnored private var grabbed: (id: UUID, payload: ClipPayload)?

    init(
        services: AppServices, notch: NotchModel, settings: SettingsStore, pictures: ClipPictures = .shared, memory: RefusalMemory = .shared,
        calendar: Calendar = .current, signTime: Duration = ClipboardModel.signTime, now: @escaping () -> Date = { Date() }
    ) {
        self.services = services
        self.notch = notch
        self.settings = settings
        self.pictures = pictures
        self.memory = memory
        self.calendar = calendar
        self.signTime = signTime
        self.now = now
    }

    // MARK: Loading

    var request: Request { Request(query: ClipSearch.words(in: query).joined(separator: " "), kind: kind, limit: limit) }
    var words: [String] { ClipSearch.words(in: query) }
    var isSearching: Bool { !words.isEmpty }

    func load() async {
        let request = request
        turn += 1
        let turn = turn
        do {
            let clips = try await services.clips.clips(matching: request.query, kind: request.kind, limit: request.limit)
            let kinds = try await services.clips.kinds()
            // With the links, and not after them: a tile that is complete from the start does not change.
            let previews = await services.linkPreviews?.saved(for: clips) ?? [:]
            guard turn == self.turn, !Task.isCancelled else { return }
            show(clips, for: request, kinds: kinds, previews: previews)
        } catch {
            guard turn == self.turn, !Task.isCancelled else { return }
            // A failed refresh is no reason to take away what is already on screen.
            if phase != .loaded { phase = .failed }
        }
    }

    func retry() async {
        phase = .loading
        await load()
    }

    /// Follows what is copied until the task is cancelled.
    func follow() async {
        ClipDrag.clean()
        // While the sign is on everything stays where it is. What changed meanwhile comes when it goes.
        for await _ in services.clips.changes() where sign == nil { await load() }
    }

    func followStatus() async {
        for await status in services.clipboard.status() {
            self.status = status
            if status.state != .off { isStarting = false }
            guard let new = status.refusal, memory.isNews(new), now().timeIntervalSince(new.date) < Self.refusalAge else { continue }
            memory.last = new.date
            refusal = new
        }
    }

    func dismissRefusal() { refusal = nil }

    /// Called near the end of what there is.
    func loadMore() { if count >= limit { limit += Self.page } }

    private func show(_ clips: [Clip], for request: Request, kinds: Set<Clip.Kind>, previews: [UUID: LinkPreview]) {
        let ids = Set(clips.map(\.id))
        // One may have come while the others were being looked for.
        self.previews = visitsSites ? previews.merging(self.previews.filter { ids.contains($0.key) }) { saved, _ in saved } : [:]
        var faces: [UUID: (clip: Clip, mayHavePicture: Bool, face: ClipFace)] = [:]
        for clip in clips {
            let mayHavePicture = mayHavePicture(clip)
            // Only what changed is looked at again.
            if let known = self.faces[clip.id], known.clip == clip, known.mayHavePicture == mayHavePicture {
                faces[clip.id] = known
            } else {
                faces[clip.id] = (clip, mayHavePicture, ClipFace(clip, mayHavePicture: mayHavePicture))
            }
        }
        self.faces = faces
        count = clips.count
        plan = ClipPlan(clips, faces: faces.mapValues(\.face), calendar: calendar)
        arrangement += 1
        self.kinds = Clip.Kind.allCases.filter(kinds.contains)
        if let kind, !kinds.contains(kind) { self.kind = nil }
        // A new search starts at its best result. Otherwise the selection stays with what it was on.
        if shown?.query != request.query || shown?.kind != request.kind || !plan.contains(selectedID) { selectedID = plan.tiles.first?.id }
        if !plan.contains(openID) { openID = nil }
        if !plan.contains(hoveredID) { hoveredID = nil }
        if kinds.isEmpty {
            pictures.forgetAll()
            ClipDrag.forget(nil)
        }
        shown = request
        phase = .loaded
    }

    // MARK: Sites

    var visitsSites: Bool { settings.settings.clipboard.previewsLinks }

    /// Whether the site of a link has a picture, or was not asked yet. The room for it is kept from the start.
    func mayHavePicture(_ clip: Clip) -> Bool {
        guard clip.kind == .link, visitsSites, services.linkPreviews != nil else { return false }
        return previews[clip.id].map { $0.imageURL != nil } ?? true
    }

    /// Asks the site of a link how it looks, once. Stops with the task.
    /// - Parameter side: of the picture, which is ready by then: both come in together.
    /// - Returns: what to `keep`.
    func visit(_ clip: Clip, side: Int) async -> LinkPreview? {
        guard let preview = await services.linkPreviews?.preview(of: clip), !Task.isCancelled else { return nil }
        if let url = preview.imageURL { _ = await pictures.site(of: clip.id, side: side, url: url) }
        return Task.isCancelled ? nil : preview
    }

    func keep(_ preview: LinkPreview, of clip: Clip) { if plan.contains(clip.id) { previews[clip.id] = preview } }

    // MARK: On, off and paused

    func turnOn() {
        isStarting = true
        settings.settings.clipboard.isEnabled = true
    }

    func pause(for time: TimeInterval?) { services.clipboard.pause(until: time.map { now().addingTimeInterval($0) }) }

    func resume() { services.clipboard.resume() }

    var isPaused: Bool { if case .paused = status?.state { true } else { false } }

    // MARK: Choosing

    var selected: Clip? { plan[selectedID]?.clip }
    var open: ClipPlan.Tile? { plan[openID] }

    func move(_ direction: ClipPlan.Direction) {
        guard let next = plan.next(from: selectedID, direction) else { return }
        selectedID = next
        if openID != nil { openID = next }
    }

    func look(at clip: Clip) {
        selectedID = clip.id
        openID = clip.id
    }

    func closeLook() { openID = nil }

    // MARK: Actions

    /// - Returns: whether it is in the clipboard now.
    @discardableResult
    func copy(_ clip: Clip, asPlainText: Bool = false) async -> Bool {
        let isPlain = asPlainText && clip.hasFormatting
        // It goes to the top as soon as it is copied, but not from under the pointer: the sign comes first.
        let mine = Sign(id: clip.id, isPlain: isPlain, turn: (sign?.turn ?? 0) + 1)
        sign = mine
        selectedID = clip.id
        do {
            try await services.clipboard.copy(clip.id, asPlainText: isPlain)
        } catch {
            endSign()
            fail(L("Não deu para copiar", "It could not be copied"))
            return false
        }
        Task {
            try? await Task.sleep(for: signTime)
            guard sign == mine else { return }
            sign = nil
            await load()
        }
        return true
    }

    func togglePin(_ clip: Clip) async {
        endSign()
        do {
            try await services.clips.setPinned(!clip.isPinned, id: clip.id)
        } catch { fail(L("Não deu para fixar", "It could not be pinned")) }
    }

    /// It leaves the disk at once. What it takes to bring it back stays in memory, and only while the way back is on screen.
    func delete(_ clip: Clip) async {
        endSign()
        let clips = services.clips
        let payload = try? await clips.payload(of: clip.id)
        let next = plan.neighbour(of: clip.id)
        do {
            try await clips.delete(id: clip.id)
        } catch { return fail(L("Não deu para apagar", "It could not be deleted")) }
        if selectedID == clip.id { selectedID = next }
        if openID == clip.id { openID = nil }
        pictures.forget(clip.id)
        ClipDrag.forget(clip.id)
        if grabbed?.id == clip.id { grabbed = nil }
        guard let payload else { return toast = NToastItem(L("Apagado", "Deleted"), symbol: "trash") }
        toast = NToastItem(L("Apagado", "Deleted"), symbol: "trash", duration: 6) { [weak self] in
            Task {
                do { try await clips.save(clip, payload: payload) } catch { self?.fail(L("Não deu para trazer de volta", "It could not be brought back")) }
            }
        }
    }

    /// Leaves the clip with the assistant and goes there. The question is left for the person to write.
    func ask(about clip: Clip) async {
        // The files themselves, where the assistant can open them.
        if clip.kind == .files, services.files != nil, services.attachments != nil {
            return services.handoff.ask(AssistantDraft(files: clip.fileURLs), in: notch)
        }
        let image = clip.kind == .image ? services.clips.imageURL(for: clip.id) : nil
        guard let context = await ClipQuestion.context(for: clip, imageURL: image) else {
            return fail(L("Esta imagem não abriu", "This image could not be opened"))
        }
        services.handoff.ask(AssistantDraft(context: context), in: notch)
    }

    func openLink(_ link: ClipLink) { if link.isWeb, let url = link.url { services.system.open(url) } }

    func reveal(_ file: URL) { services.system.revealInFinder(file) }

    private func endSign() {
        guard sign != nil else { return }
        sign = nil
        Task { await load() }
    }

    private func fail(_ message: String) { toast = NToastItem(message, symbol: "exclamationmark.triangle") }

    // MARK: Dragging

    /// The formatting has to be read before the drag starts, and the pointer being there is the first sign of one.
    func prepareToDrag(_ clip: Clip) async {
        guard clip.hasFormatting, grabbed?.id != clip.id, let payload = try? await services.clips.payload(of: clip.id), !Task.isCancelled else { return }
        grabbed = (clip.id, payload)
    }

    func dragged(_ clip: Clip) -> NSItemProvider {
        ClipDrag.provider(
            for: clip, payload: grabbed?.id == clip.id ? grabbed?.payload : nil, imageURL: clip.kind == .image ? services.clips.imageURL(for: clip.id) : nil
        )
    }
}

/// The last refusal the person was told about, so that opening the panel again does not repeat it.
final class RefusalMemory {
    static let shared = RefusalMemory()
    var last: Date?
    func isNews(_ refusal: ClipRefusal) -> Bool { last.map { refusal.date > $0 } ?? true }
}
