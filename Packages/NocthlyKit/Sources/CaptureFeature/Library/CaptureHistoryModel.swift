import Foundation
import NocthlyCapture
import NocthlyCore
import NocthlyDesign
import Observation

/// The history of captures: what is shown, what is selected and what can be done to it.
@Observable
final class CaptureHistoryModel {
    nonisolated enum Phase: Hashable, Sendable {
        case loading
        case loaded
        case failed(String)
    }

    nonisolated enum Filter: Hashable, CaseIterable, Sendable {
        case all, images, videos

        var title: String {
            switch self {
            case .all: L("Tudo", "All")
            case .images: L("Imagens", "Images")
            case .videos: L("Vídeos", "Videos")
            }
        }

        var symbol: String {
            switch self {
            case .all: "square.grid.2x2"
            case .images: "photo"
            case .videos: "video"
            }
        }

        func accepts(_ item: CaptureItem) -> Bool {
            switch self {
            case .all: true
            case .images: item.kind == .screenshot
            case .videos: item.kind == .recording
            }
        }
    }

    struct Day: Identifiable, Hashable {
        /// Midnight.
        var id: Date
        var items: [CaptureItem]
        /// How the items are laid out.
        fileprivate(set) var rows: [Row] = []
    }

    struct Row: Identifiable, Hashable {
        /// Of the first picture.
        var id: UUID
        var tiles: [Tile]
        var height: CGFloat
    }

    struct Tile: Identifiable, Hashable {
        var item: CaptureItem
        var width: CGFloat
        var id: UUID { item.id }
    }

    /// Enough for years of use; older ones stay in the folder.
    static let limit = 10_000
    /// What the rows fill: the panel without its margins.
    static let width = NotchLayout.panelWidth - NTheme.Space.inset * 2

    private(set) var phase: Phase = .loading
    private(set) var items: [CaptureItem] = [] { didSet { arrange() } }
    var filter: Filter = .all { didSet { if filter != oldValue { arrange() } } }
    var query = "" { didSet { if query != oldValue { arrange() } } }
    /// What is on screen, newest first.
    private(set) var days: [Day] = []
    /// Where the keyboard is.
    var selectedID: UUID?
    /// Chosen together, to copy, save or delete them at once.
    private(set) var picked: Set<UUID> = []
    /// Where a choice with Shift counts from.
    @ObservationIgnored private var anchor: UUID?
    /// Grows with every reload, for pictures of files that changed under the same name.
    private(set) var revision = 0
    private(set) var recording: RecordingState = .idle
    private(set) var isStopping = false
    private(set) var starts = CaptureStart.allCases
    /// Captures whose files are about to be deleted, waiting for an answer.
    var deleting: [CaptureItem] = []
    var isAskingToDelete: Bool {
        get { !deleting.isEmpty }
        set { if !newValue { deleting = [] } }
    }
    /// The window of macOS that chooses a folder would show in a call, so it asks first.
    var isAskingToPickFolder = false
    var toast: NToastItem?

    let thumbnails: ThumbnailStore
    let drafts: CaptureDrafts
    /// Where in each picture the words searched for are.
    let words: WordFinder
    let services: AppServices
    private let copier: CaptureCopier
    private let calendar: Calendar
    private let defaults: UserDefaults
    /// What the search reads of each capture. Preparing it is the slow part, so it happens once and off the main thread.
    @ObservationIgnored private var texts: [UUID: SearchText] = [:]

    init(
        services: AppServices, thumbnails: ThumbnailStore = .shared, drafts: CaptureDrafts = .shared,
        words: WordFinder = .shared, copier: CaptureCopier? = nil, calendar: Calendar = .current,
        defaults: UserDefaults = .standard
    ) {
        self.services = services
        self.thumbnails = thumbnails
        self.drafts = drafts
        self.words = words
        self.copier = copier ?? CaptureCopier(system: services.system)
        self.calendar = calendar
        self.defaults = defaults
        starts = CaptureStart.ordered(last: CaptureStart.last(in: defaults))
    }

    // MARK: Loading

    /// Loads and follows changes until the task is cancelled.
    func follow() async {
        let changes = services.captures.changes()
        await load()
        for await _ in changes { await load() }
    }

    func load() async {
        do {
            let items = try await services.captures.captures(limit: Self.limit)
            guard !Task.isCancelled else { return }
            revision += 1
            starts = CaptureStart.ordered(last: CaptureStart.last(in: defaults))
            self.items = items
            phase = .loaded
            texts = await SearchText.of(items, known: texts)
            if isSearching { arrange() }
        } catch {
            guard !Task.isCancelled else { return }
            // A failed refresh is no reason to take away what is already on screen.
            if phase != .loaded { phase = .failed(CaptureText.message(for: error)) }
        }
    }

    func retry() async {
        phase = .loading
        await load()
    }

    func followRecording() async {
        for await state in services.capture.recordingState() { recording = state }
    }

    // MARK: Permission

    var permission: PermissionPhase { services.permissionCenter.phase(of: .screenRecording) }
    var needsPermission: Bool { services.permissionCenter.isKnown(.screenRecording) && !permission.isGranted }

    /// For as long as the screen is here.
    func followPermission() async { await services.permissionCenter.watch([.screenRecording]) }

    func requestPermission() async { await services.permissionCenter.ask(.screenRecording) }

    func reopen() { services.system.reopen() }

    // MARK: Filtering

    private func arrange() {
        let words = query.split(whereSeparator: \.isWhitespace).map { SearchText.folded(String($0)) }
        var days: [Day] = []
        // The items come newest first, so a day is worked out once for all of its captures.
        var day: (range: Range<Date>, name: SearchText)?
        for item in items where filter.accepts(item) {
            if day?.range.contains(item.createdAt) != true {
                let start = calendar.startOfDay(for: item.createdAt)
                let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
                day = (start..<end, SearchText(words.isEmpty ? "" : CaptureText.day(item.createdAt)))
            }
            guard let day else { continue }
            if !words.isEmpty {
                let text = texts[item.id] ?? SearchText(item)
                guard words.allSatisfy({ text.contains($0) || day.name.contains($0) }) else { continue }
            }
            if days.last?.id == day.range.lowerBound {
                days[days.count - 1].items.append(item)
            } else {
                days.append(Day(id: day.range.lowerBound, items: [item]))
            }
        }
        for index in days.indices { days[index].rows = Self.rows(of: days[index].items) }
        self.days = days
        if !picked.isEmpty { picked.formIntersection(days.lazy.flatMap(\.items).map(\.id)) }
        if let selectedID, !days.contains(where: { $0.items.contains { $0.id == selectedID } }) { self.selectedID = nil }
    }

    private static func rows(of items: [CaptureItem]) -> [Row] {
        Mosaic.rows(items.map(Mosaic.ratio), width: width).map { row in
            Row(
                id: items[row.items.lowerBound].id, tiles: zip(items[row.items], row.widths).map { Tile(item: $0, width: $1) },
                height: row.height
            )
        }
    }

    var isSearching: Bool { !query.allSatisfy(\.isWhitespace) }
    var selected: CaptureItem? { items.first { $0.id == selectedID } }

    // MARK: Moving the selection

    enum Direction { case left, right, up, down }

    /// Moves over the mosaic as it looks: up and down go to the picture that is closest to the middle of this one.
    /// - Parameter extending: Shift, to choose everything on the way.
    func move(_ direction: Direction, extending: Bool = false) {
        let rows = days.flatMap(\.rows)
        guard let first = rows.first?.tiles.first else { return }
        guard let selectedID, let row = rows.firstIndex(where: { $0.tiles.contains { $0.id == selectedID } }),
              let column = rows[row].tiles.firstIndex(where: { $0.id == selectedID })
        else {
            selectedID = first.id
            return
        }
        let next: UUID? = switch direction {
        case .left: column > 0 ? rows[row].tiles[column - 1].id : row > 0 ? rows[row - 1].tiles.last?.id : nil
        case .right:
            column + 1 < rows[row].tiles.count ? rows[row].tiles[column + 1].id : row + 1 < rows.count ? rows[row + 1].id : nil
        case .up: row > 0 ? Self.closest(to: Self.middle(of: column, in: rows[row]), in: rows[row - 1]) : nil
        case .down: row + 1 < rows.count ? Self.closest(to: Self.middle(of: column, in: rows[row]), in: rows[row + 1]) : nil
        }
        guard let next else { return }
        if extending, picked.isEmpty { pick(selectedID) }
        self.selectedID = next
        if extending { pick(through: next) }
    }

    private static func middle(of column: Int, in row: Row) -> CGFloat {
        row.tiles[..<column].reduce(0) { $0 + $1.width + Mosaic.spacing } + row.tiles[column].width / 2
    }

    private static func closest(to x: CGFloat, in row: Row) -> UUID? {
        row.tiles.indices.min { abs(middle(of: $0, in: row) - x) < abs(middle(of: $1, in: row) - x) }.map { row.tiles[$0].id }
    }

    // MARK: Choosing several

    var isPicking: Bool { !picked.isEmpty }

    /// In the order of the screen.
    var pickedItems: [CaptureItem] { days.flatMap(\.items).filter { picked.contains($0.id) } }

    /// Adds a capture to the choice, or takes it out.
    func pick(_ id: UUID) {
        if picked.remove(id) == nil { picked.insert(id) }
        anchor = id
        selectedID = id
    }

    /// Everything from the last one chosen to this one.
    func pick(through id: UUID) {
        let shown = days.flatMap(\.items).map(\.id)
        guard let end = shown.firstIndex(of: id) else { return }
        guard let anchor, let start = shown.firstIndex(of: anchor) else { return pick(id) }
        picked = Set(shown[min(start, end)...max(start, end)])
        selectedID = id
    }

    func pickAll() { picked = Set(days.lazy.flatMap(\.items).map(\.id)) }

    func endPicking() {
        picked = []
        anchor = nil
    }

    // MARK: Actions

    func copy(_ item: CaptureItem) async {
        do {
            try await copier.copy(item)
            toast = NToastItem(item.kind == .screenshot ? L("Copiada", "Copied") : L("Vídeo copiado", "Video copied"), symbol: "checkmark")
        } catch { fail(error) }
    }

    func copyPicked() async {
        let items = pickedItems
        if let item = items.first, items.count == 1 {
            await copy(item)
        } else {
            let files = items.map(\.fileURL).filter(CaptureStore.exists)
            guard !files.isEmpty else { return fail(CaptureFileError.missing) }
            copier.copyFiles(files)
            toast = NToastItem(L("\(files.count) copiadas", "\(files.count) copied"), symbol: "checkmark")
        }
        endPicking()
    }

    /// Copies of the chosen captures in another folder.
    func savePicked() async {
        if await services.meetingControl.isInCall() { isAskingToPickFolder = true } else { await pickFolder() }
    }

    func pickFolder() async {
        let items = pickedItems
        guard !items.isEmpty, let folder = await services.system.pickFolder(prompt: L("Salvar aqui", "Save here")) else { return }
        do {
            let copies = try await CaptureStore.copy(items.map(\.fileURL), to: folder)
            let system = services.system
            toast = NToastItem(
                copies.count == 1 ? L("Salva em \(folder.lastPathComponent)", "Saved to \(folder.lastPathComponent)")
                    : L("\(copies.count) salvas em \(folder.lastPathComponent)", "\(copies.count) saved to \(folder.lastPathComponent)"),
                symbol: "checkmark", actionTitle: L("Mostrar", "Show"), duration: 6
            ) { if let first = copies.first { system.revealInFinder(first) } }
            endPicking()
        } catch { fail(error) }
    }

    func reveal(_ item: CaptureItem) {
        guard CaptureStore.exists(item.fileURL) else { return fail(CaptureFileError.missing) }
        services.system.revealInFinder(item.fileURL)
    }

    /// Forgets the capture and leaves the file where it is, so it can be undone.
    func remove(_ item: CaptureItem) async {
        selectNeighbour(of: item)
        do {
            try await services.captures.delete(id: item.id, deletingFile: false)
            // Nothing can open it any more, and quitting would still ask about its changes.
            let draft = drafts[item.id]
            drafts.remove(item.id)
            let (services, drafts) = (services, drafts)
            let message = L("Fora da lista. O arquivo ficou na pasta.", "Removed from the list. The file is still in its folder.")
            toast = NToastItem(message, duration: 6) {
                if let draft { drafts.keep(draft, for: item.id) }
                Task { try? await services.captures.save(item) }
            }
        } catch { fail(error) }
    }

    /// Cannot be undone: ask first, with `deleting`.
    func deleteFiles(of items: [CaptureItem]) async {
        guard let first = items.first else { return }
        if items.count == 1 { selectNeighbour(of: first) } else { endPicking() }
        do {
            for item in items {
                try await services.captures.delete(id: item.id, deletingFile: true)
                drafts.remove(item.id)
            }
            picked.subtract(items.map(\.id))
            toast = NToastItem(items.count == 1 ? L("Apagada", "Deleted") : L("\(items.count) apagadas", "\(items.count) deleted"), symbol: "trash")
        } catch { fail(error) }
    }

    private func selectNeighbour(of item: CaptureItem) {
        guard selectedID == item.id else { return }
        let shown = days.flatMap(\.items)
        guard let index = shown.firstIndex(where: { $0.id == item.id }) else { return }
        selectedID = (index + 1 < shown.count ? shown[index + 1] : index > 0 ? shown[index - 1] : nil)?.id
    }

    /// For when there is no `CaptureFlow` around to do it.
    func stopRecording() async {
        guard case .recording = recording, !isStopping else { return }
        isStopping = true
        defer { isStopping = false }
        do {
            let item = try await services.capture.stopRecording()
            try await services.captures.save(item)
        } catch { fail(error) }
    }

    /// Says so when it is not there: nothing is being saved, so this Mac is no answer.
    func openFolder(of settings: AppSettings) {
        let files = (services.capture as? any DetailedCaptureService)?.files ?? CaptureFiles()
        // A drive that is stuck takes seconds to answer, so not here.
        Task {
            do {
                services.system.open(try await Task.detached {
                    var capture = settings.capture
                    capture.folder = settings.folder(for: .captures)
                    return try files.folder(for: capture)
                }.value)
            } catch { fail(error) }
        }
    }

    private func fail(_ error: any Error) {
        toast = NToastItem(CaptureText.message(for: error), symbol: "exclamationmark.triangle", duration: 6)
    }
}

/// Text without case or accents, as bytes: comparing those is many times faster than comparing characters.
nonisolated struct SearchText: Sendable {
    private let source: String
    private let bytes: [UInt8]

    init(_ text: String) {
        source = text
        bytes = Self.folded(text)
    }

    init(_ item: CaptureItem) { self.init(Self.source(of: item)) }

    private static func source(of item: CaptureItem) -> String { "\(item.recognizedText) \(item.fileURL.lastPathComponent)" }

    static func folded(_ text: String) -> [UInt8] {
        Array(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).precomposedStringWithCanonicalMapping.utf8)
    }

    func contains(_ word: [UInt8]) -> Bool { word.isEmpty || memmem(bytes, bytes.count, word, word.count) != nil }

    /// Keeps the ones in `known` whose capture did not change.
    @concurrent static func of(_ items: [CaptureItem], known: [UUID: SearchText]) async -> [UUID: SearchText] {
        var texts: [UUID: SearchText] = [:]
        texts.reserveCapacity(items.count)
        for item in items {
            if let text = known[item.id], text.source == source(of: item) { texts[item.id] = text } else { texts[item.id] = SearchText(item) }
        }
        return texts
    }
}
