import Foundation
import Observation

/// Voice in a field: what the person says appears in it, for them to read, change and send. It sends nothing by itself.
///
/// Whoever makes it keeps it for longer than the view of the field. The panel closes while macOS asks for the
/// microphone, and when the person clicks somewhere else, and what was said is there when it opens again.
@MainActor
@Observable
public final class FieldDictation {
    public enum Phase: Hashable, Sendable {
        case off
        /// The microphone is about to open. With a number, the language is being downloaded first.
        case preparing(progress: Double?)
        case listening
        /// The microphone is closed, and the last words settle.
        case settling
    }

    /// Where the words go, for as long as it is on screen.
    public struct Field {
        let id: UUID
        let read: @MainActor () -> String
        let write: @MainActor (String) -> Void
        let caret: @MainActor () -> Int?

        /// - Parameter caret: where the person left it, in UTF-16 units.
        public init(
            id: UUID, read: @escaping @MainActor () -> String, write: @escaping @MainActor (String) -> Void,
            caret: @escaping @MainActor () -> Int? = { nil }
        ) {
            self.id = id
            self.read = read
            self.write = write
            self.caret = caret
        }
    }

    public private(set) var phase = Phase.off
    /// How loud the voice is, from 0 to 1.
    public private(set) var level: Float = 0
    /// Why nothing is heard, or no longer. Until the next try, or until it is dismissed.
    public private(set) var problem: DictationProblem?
    /// The words that may still change, in UTF-16 units of the field.
    public private(set) var unsettled: NSRange?

    @ObservationIgnored private let service: (any DictationService)?
    @ObservationIgnored private let permissions: PermissionCenter
    @ObservationIgnored private let keepsText: Bool
    @ObservationIgnored private let vocabulary: @MainActor () async -> [String]

    @ObservationIgnored private var field: Field?
    @ObservationIgnored private var isOnScreen = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var isAsking = false
    /// It was asked for with no field on screen. One that comes until then listens at once.
    @ObservationIgnored private var isDueUntil: ContinuousClock.Instant?
    @ObservationIgnored private var text: DictationText?
    /// What the field had after the last change made here. Anything else came from the person.
    @ObservationIgnored private var written = ""
    /// What the field has since something was said in it, for the next view of it.
    @ObservationIgnored private var kept: String?
    @ObservationIgnored private var keptBefore: String?

    /// The panel is back this long after macOS had its answer, or the person went somewhere else.
    static let returnLimit = Duration.seconds(5)

    /// - Parameter keepsText: the text of the field goes away with its view, so what was said is kept here.
    public convenience init(_ services: AppServices, keepsText: Bool = false) {
        self.init(service: services.dictation, permissions: services.permissionCenter, keepsText: keepsText) {
            [glossary = services.glossary, desk = services.projectDesk] in
            ((try? await glossary?.terms(in: desk.current?.id)) ?? []).map(\.term)
        }
    }

    /// - Parameter vocabulary: names and terms to favour.
    public init(
        service: (any DictationService)?, permissions: PermissionCenter, keepsText: Bool = false,
        vocabulary: @escaping @MainActor () async -> [String] = { [] }
    ) {
        self.service = service
        self.permissions = permissions
        self.keepsText = keepsText
        self.vocabulary = vocabulary
    }

    /// Without it, there is no button.
    public var isAvailable: Bool { service != nil }
    public var isOn: Bool { phase != .off }

    /// Whether it was made with these services.
    public func belongs(to services: AppServices) -> Bool { permissions === services.permissionCenter }

    // MARK: What the person does

    /// The button: starts, or ends and keeps what was said.
    public func press() {
        switch phase {
        case .off, .settling: start()
        case .preparing, .listening: finish()
        }
    }

    public func start() {
        guard let service else { return }
        stop()
        problem = nil
        guard let field, isOnScreen else {
            isDueUntil = .now + Self.returnLimit
            return
        }
        text = nil
        written = field.read()
        keptBefore = kept
        kept = written.isEmpty ? nil : written
        phase = .preparing(progress: nil)
        task = Task { await self.run(service) }
    }

    /// Closes the microphone and keeps what was said.
    public func finish() {
        switch phase {
        case .off, .settling: break
        case .preparing: stop()
        case .listening:
            phase = .settling
            level = 0
            Task { [service] in await service?.finish() }
        }
    }

    /// Closes the microphone and puts back what the field had.
    public func giveUp() {
        guard isOn else { return }
        if let text, let field, field.read() == written {
            field.write(text.original)
            written = text.original
        }
        kept = keptBefore
        stop()
    }

    /// The words did what they were for, so they do not come back with the next view of the field.
    public func forget() {
        stop()
        kept = nil
    }

    public func dismissProblem() { problem = nil }

    // MARK: The field

    public func enter(_ field: Field) {
        follow()
        // Another field took the place of the one that was listening.
        if isOn, !isAsking { stop() }
        self.field = field
        isOnScreen = true
        if keepsText, let kept, field.read().isEmpty {
            field.write(kept)
            written = field.read()
        }
        let isDue = isDueUntil.map { ContinuousClock.now < $0 } ?? false
        isDueUntil = nil
        if isDue { start() }
    }

    public func leave(_ id: UUID) {
        guard field?.id == id else { return }
        follow()
        isOnScreen = false
        // The panel folds away from the question of macOS and comes back after the answer.
        if !isAsking { finish() }
        if !isOn { field = nil }
    }

    /// The person wrote, cleared or sent what was there. The words said so far are theirs now, and no more come.
    public func fieldChanged(to new: String) {
        guard new != written else { return }
        if isOn { stop() }
        written = new
        if kept != nil { kept = new.isEmpty ? nil : new }
    }

    /// After the last word that was said. `nil` once the text is another.
    public func caret(in text: String) -> Int? { text == written ? self.text?.caret : nil }

    private func follow() {
        if let field { fieldChanged(to: field.read()) }
    }

    // MARK: Listening

    private func run(_ service: any DictationService) async {
        isAsking = true
        let isAllowed = await permissions.ask(.microphone)
        guard !Task.isCancelled else { return }
        isAsking = false
        guard isAllowed else { return end(.notAllowed) }
        guard let field, isOnScreen else {
            stop()
            isDueUntil = .now + Self.returnLimit
            return
        }
        let start = DictationText(field: field.read(), caret: field.caret())
        text = start
        written = start.original
        do {
            for try await update in service.listen(locale: nil, vocabulary: await vocabulary()) {
                guard !Task.isCancelled else { return }
                take(update)
            }
            if !Task.isCancelled { end(nil) }
        } catch {
            if !Task.isCancelled { end(error as? DictationProblem ?? .stopped) }
        }
    }

    private func take(_ update: DictationUpdate) {
        switch update {
        case .preparing(let progress): phase = .preparing(progress: progress)
        case .listening: if phase != .settling { phase = .listening }
        case .level(let level): if phase == .listening, self.level != level { self.level = level }
        case .text(let settled, let volatile):
            follow()
            guard isOn, var text, let field else { return }
            text.hear(settled: settled, volatile: volatile)
            self.text = text
            field.write(text.text)
            written = field.read()
            kept = written.isEmpty ? nil : written
            unsettled = text.volatileRange
        }
    }

    private func end(_ problem: DictationProblem?) {
        // Somebody who left does not come back to an old problem.
        self.problem = isOnScreen || problem == .notAllowed ? problem : nil
        stop()
    }

    private func stop() {
        task?.cancel()
        task = nil
        isAsking = false
        phase = .off
        level = 0
        unsettled = nil
        if !isOnScreen { field = nil }
    }
}
