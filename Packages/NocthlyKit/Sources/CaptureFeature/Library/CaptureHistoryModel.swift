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
    }

    /// Enough for years of use; older ones stay in the folder.
    static let limit = 10_000
    static let columns = 4

    private(set) var phase: Phase = .loading
    private(set) var items: [CaptureItem] = [] { didSet { arrange() } }
    var filter: Filter = .all { didSet { if filter != oldValue { arrange() } } }
    var query = "" { didSet { if query != oldValue { arrange() } } }
    /// What is on screen, newest first.
    private(set) var days: [Day] = []
    var selectedID: UUID?
    /// Grows with every reload, for pictures of files that changed under the same name.
    private(set) var revision = 0
    private(set) var permission: PermissionStatus = .unknown
    private(set) var recording: RecordingState = .idle
    private(set) var isStopping = false
    /// A capture whose file is about to be deleted, waiting for an answer.
    var deleting: CaptureItem?
    var isAskingToDelete: Bool {
        get { deleting != nil }
        set { if !newValue { deleting = nil } }
    }
    var toast: NToastItem?

    let thumbnails: ThumbnailStore
    let drafts: CaptureDrafts
    private let services: AppServices
    private let copier: CaptureCopier
    private let calendar: Calendar
    /// What the search reads of each capture. Preparing it is the slow part, so it happens once and off the main thread.
    @ObservationIgnored private var texts: [UUID: SearchText] = [:]

    init(
        services: AppServices, thumbnails: ThumbnailStore = .shared, drafts: CaptureDrafts = .shared,
        copier: CaptureCopier? = nil, calendar: Calendar = .current
    ) {
        self.services = services
        self.thumbnails = thumbnails
        self.drafts = drafts
        self.copier = copier ?? CaptureCopier(system: services.system)
        self.calendar = calendar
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

    func checkPermission() async { permission = await services.permissions.status(of: .screenRecording) }

    func requestPermission() async { permission = await services.permissions.request(.screenRecording) }

    var needsPermission: Bool { permission == .denied || permission == .notDetermined }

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
        self.days = days
        if let selectedID, !days.contains(where: { $0.items.contains { $0.id == selectedID } }) { self.selectedID = nil }
    }

    var isSearching: Bool { !query.allSatisfy(\.isWhitespace) }
    var selected: CaptureItem? { items.first { $0.id == selectedID } }

    // MARK: Moving the selection

    enum Direction { case left, right, up, down }

    /// Moves over the grid as it looks: each day begins a new row.
    func move(_ direction: Direction) {
        let rows = days.flatMap { day in
            stride(from: 0, to: day.items.count, by: Self.columns).map { day.items[$0..<min($0 + Self.columns, day.items.count)].map(\.id) }
        }
        guard let first = rows.first?.first else { return }
        guard let selectedID, let row = rows.firstIndex(where: { $0.contains(selectedID) }), let column = rows[row].firstIndex(of: selectedID) else {
            self.selectedID = first
            return
        }
        switch direction {
        case .left: self.selectedID = column > 0 ? rows[row][column - 1] : row > 0 ? rows[row - 1].last : selectedID
        case .right:
            self.selectedID = column + 1 < rows[row].count ? rows[row][column + 1] : row + 1 < rows.count ? rows[row + 1].first : selectedID
        case .up: if row > 0 { self.selectedID = rows[row - 1][min(column, rows[row - 1].count - 1)] }
        case .down: if row + 1 < rows.count { self.selectedID = rows[row + 1][min(column, rows[row + 1].count - 1)] }
        }
    }

    // MARK: Actions

    func copy(_ item: CaptureItem) async {
        do {
            try await copier.copy(item)
            let message = item.kind == .screenshot ? L("Imagem copiada", "Image copied") : L("Vídeo copiado", "Video copied")
            toast = NToastItem(message, symbol: "checkmark")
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
            let services = services
            let message = L("Saiu do histórico. O arquivo continua na pasta.", "Removed from the history. The file is still in its folder.")
            toast = NToastItem(message, duration: 6) {
                Task { try? await services.captures.save(item) }
            }
        } catch { fail(error) }
    }

    /// Cannot be undone: ask first, with `deleting`.
    func deleteFile(of item: CaptureItem) async {
        selectNeighbour(of: item)
        do {
            try await services.captures.delete(id: item.id, deletingFile: true)
            drafts.remove(item.id)
            toast = NToastItem(L("Arquivo apagado", "File deleted"), symbol: "trash")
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

    func openFolder(of settings: AppSettings.Capture) {
        let files = (services.capture as? any DetailedCaptureService)?.files ?? CaptureFiles()
        do { services.system.open(try files.folder(for: settings)) } catch { fail(error) }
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
