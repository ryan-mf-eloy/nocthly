import NocthlyCore
import Observation
import SwiftUI

/// What goes on with the actions of the widgets of one conversation: which are open, what was written for them, what is on
/// its way and what was done. Whoever keeps the conversation keeps this, so nothing is lost when the panel closes.
@Observable
public final class WidgetDesk {
    /// A thing on one of the widgets. The same thing can be on several.
    public nonisolated struct Place: Hashable, Sendable {
        /// The id of its `WidgetView`.
        var card: String
        var connectionID: UUID?
        var thing: String

        public init(card: String, connectionID: UUID?, thing: String) {
            self.card = card
            self.connectionID = connectionID
            self.thing = thing
        }
    }

    private nonisolated struct Left: Hashable {
        var connectionID: UUID
        var thing: String
        var kind: WidgetAction.Kind

        init(_ action: WidgetAction, _ kind: WidgetAction.Kind? = nil) {
            (connectionID, thing, self.kind) = (action.connectionID, action.thing, kind ?? action.kind)
        }
    }

    /// Everything done in this conversation, the oldest first.
    public private(set) var deeds: [WidgetDeed] = []
    /// One action at a time for each thing.
    private(set) var drafts: [Place: WidgetActionDraft] = [:]
    /// The rows of lists that show what can be done.
    private(set) var unfolded: Set<Place> = []
    /// What the service said this person cannot do, by its thing. Not asked again.
    private var closed: Set<Left> = []

    /// Whether its connection still can. Asked while drawing, so what it reads is observed.
    @ObservationIgnored public var allows: (WidgetAction) -> Bool = { _ in true }
    /// Whether what is on its way waits for an approval somewhere else on the screen.
    @ObservationIgnored public var isWaiting: (WidgetActionDraft) -> Bool = { _ in false }

    @ObservationIgnored private let acting: any WidgetActing
    @ObservationIgnored private let conversationID: UUID?
    /// Written for an action and not sent.
    @ObservationIgnored private var left: [Left: String] = [:]

    public init(_ acting: any WidgetActing, conversationID: UUID?) {
        self.acting = acting
        self.conversationID = conversationID
    }

    /// Brings what was done before.
    public func load() async {
        guard let conversationID else { return }
        let stored = await acting.deeds(in: conversationID)
        deeds = stored + deeds.filter { deed in !stored.contains { $0.id == deed.id } }
    }

    /// The conversation was erased.
    public func clear() {
        deeds = []
        drafts = [:]
        left = [:]
    }

    /// Something was opened, or is on its way.
    public var isBusy: Bool { !drafts.isEmpty }

    /// What takes room on the widgets. Whatever is around them moves along when it changes.
    public struct Layout: Equatable {
        fileprivate var unfolded: Set<Place>
        fileprivate var open: [Place: String]
        fileprivate var stages: [Place: WidgetActionDraft.Stage]
        fileprivate var deeds: Int
    }

    public var layout: Layout {
        Layout(unfolded: unfolded, open: drafts.mapValues(\.action.id), stages: drafts.mapValues(\.stage), deeds: deeds.count)
    }

    /// The one that is waiting for exactly this call: on its way, or asking what it still lacks.
    public func draft(sending arguments: JSONValue, to tool: String, of connectionID: UUID) -> WidgetActionDraft? {
        drafts.values.first { draft in
            let action = draft.action
            guard action.connectionID == connectionID else { return false }
            return switch draft.stage {
            case .working: action.tool == tool && action.arguments(with: draft.input) == arguments
            case .asking: action.question?.tool == tool && action.question?.arguments == arguments
            case .ready, .failed: false
            }
        }
    }

    // MARK: What there is to do

    func actions(_ open: [WidgetAction]) -> [WidgetAction] { open.filter { allows($0) && !closed.contains(Left($0)) } }

    /// - Parameter date: when the service told what the widget shows.
    func lastDeed(at place: Place, since date: Date?) -> WidgetDeed? {
        deeds.last { $0.action.connectionID == place.connectionID && $0.action.thing == place.thing && $0.isAfter(date) }
    }

    func toggle(_ place: Place) {
        if unfolded.remove(place) == nil { unfolded.insert(place) }
    }

    // MARK: One action

    /// - Parameters:
    ///   - title: what the widget calls the thing.
    ///   - serviceID: of the catalogue, which decides some of the words.
    public func open(_ action: WidgetAction, at place: Place, title: String, serviceID: String?) {
        guard drafts[place]?.stage != .working else { return }
        let draft = WidgetActionDraft(action, text: left[Left(action)] ?? "", title: title, serviceID: serviceID)
        drafts[place] = draft
        if action.question != nil { ask(draft, at: place) }
    }

    /// The way back. What was written waits for the next time.
    func leave(_ place: Place) {
        guard let draft = drafts[place], draft.stage != .working else { return }
        left[Left(draft.action)] = draft.text.isEmpty ? nil : draft.text
        drafts[place] = nil
    }

    /// The person confirmed it.
    public func confirm(_ place: Place) {
        guard let draft = drafts[place], draft.canGo else { return }
        guard draft.action.question == nil else { return ask(draft, at: place) }
        draft.stage = .working
        let action = draft.action, input = draft.input
        // Not of the screen: it goes on with the panel closed.
        Task {
            do {
                let deed = try await acting.perform(action, input: input, in: conversationID)
                deeds.append(deed)
                left[Left(action)] = nil
                drafts[place] = nil
            } catch WidgetActionError.notApproved {
                draft.stage = .ready
            } catch is CancellationError {
                draft.stage = .ready
            } catch {
                fail(draft, error)
            }
        }
    }

    private func ask(_ draft: WidgetActionDraft, at place: Place) {
        draft.stage = .asking
        let action = draft.action
        Task {
            do {
                draft.take(try await acting.prepare(action, in: conversationID))
            } catch {
                fail(draft, error)
            }
        }
    }

    private func fail(_ draft: WidgetActionDraft, _ error: any Error) {
        let known = error as? WidgetActionError
        if known == .isOwn {
            for kind in [WidgetAction.Kind.approve, .requestChanges] { closed.insert(Left(draft.action, kind)) }
        }
        draft.stage = .failed(error.localizedDescription, canRetry: known?.canRetry ?? true)
    }

    /// For pictures.
    func show(
        _ stage: WidgetActionDraft.Stage, _ action: WidgetAction, at place: Place, title: String = "", serviceID: String?, text: String = "", choice: String? = nil
    ) {
        let draft = WidgetActionDraft(action, text: text, title: title, serviceID: serviceID)
        draft.stage = stage
        if let choice { draft.choice = choice }
        drafts[place] = draft
        unfolded.insert(place)
    }

    func show(_ deeds: [WidgetDeed]) { self.deeds = deeds }
}

/// An action that was opened, until it is done or left.
@Observable
public final class WidgetActionDraft {
    enum Stage: Hashable {
        /// The service is being asked for what the action still lacks.
        case asking
        case ready
        case working
        case failed(String, canRetry: Bool)
    }

    private(set) var action: WidgetAction
    fileprivate(set) var stage: Stage
    private let title: String
    private let serviceID: String?
    var text: String
    var choice: String?
    /// For a control, which has no word for nothing.
    var chosen: String {
        get { choice ?? "" }
        set { choice = newValue }
    }

    init(_ action: WidgetAction, text: String, title: String, serviceID: String?) {
        self.action = action
        self.text = text
        self.title = title
        self.serviceID = serviceID
        stage = .ready
        choice = Self.firstChoice(of: action)
    }

    fileprivate func take(_ ready: WidgetAction) {
        action = ready
        choice = choice ?? Self.firstChoice(of: ready)
        stage = .ready
    }

    /// A way to merge has a usual one. Where a thing goes next is for the person to say, unless there is only one way to go.
    private static func firstChoice(of action: WidgetAction) -> String? {
        guard case .choice(_, let options)? = action.input, action.kind == .merge || options.count == 1 else { return nil }
        return options.first?.id
    }

    /// The person confirmed it. Before that it only reads.
    public var isConfirmed: Bool { stage == .working }

    /// What is about to happen, and to what.
    public var sentence: String { WidgetActionText.sentence(action, title: title, serviceID: serviceID) }
    /// What else goes along, in words: the commit, the people, and what the person chose or wrote.
    public var details: [String] {
        let said: String? = if case .choice(_, let options)? = action.input {
            options.first { $0.id == choice }.map { WidgetActionText.choice($0, for: action.kind) }
        } else { input }
        return WidgetActionText.facts(action) + (said.map { [$0] } ?? [])
    }

    /// On the button that makes it happen.
    public var confirmation: String { WidgetActionText.confirmation(action, serviceID: serviceID) }

    /// There, by the person: an archived mail comes back, a comment can be deleted.
    public var canBeUndone: Bool { action.kind != .merge }

    /// What goes to the service. Nothing for words that were left out.
    var input: String? {
        switch action.input {
        case .text?: text.contains { !$0.isWhitespace } ? text.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        case .choice?: choice
        case nil: nil
        }
    }

    var canGo: Bool {
        switch stage {
        case .asking, .working, .failed(_, canRetry: false): return false
        case .ready, .failed: break
        }
        if action.question != nil { return true }
        return switch action.input {
        case .text(_, isRequired: true)?, .choice?: input != nil
        case .text?, nil: true
        }
    }
}

extension WidgetAction {
    /// Opening it is asking for a place to write.
    var startsWriting: Bool { if case .text(_, isRequired: true)? = input { true } else { false } }
}

/// Whose widget it is, for what is drawn inside it.
nonisolated struct WidgetSource: Equatable, Sendable {
    var card = ""
    var connectionID: UUID?
    var serviceID: String?
    var name = ""
    var account: String?
    /// When the service answered.
    var date: Date?

    func place(of thing: String) -> WidgetDesk.Place { .init(card: card, connectionID: connectionID, thing: thing) }
}

private nonisolated struct WidgetDeskKey: EnvironmentKey {
    static let defaultValue: WidgetDesk? = nil
}

private nonisolated struct WidgetRevealKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable (String) -> Void = { _ in }
}

private nonisolated struct WidgetSourceKey: EnvironmentKey {
    static let defaultValue = WidgetSource()
}

nonisolated extension EnvironmentValues {
    /// Lets the widgets below do things. Without it they only show.
    public var widgetDesk: WidgetDesk? {
        get { self[WidgetDeskKey.self] }
        set { self[WidgetDeskKey.self] = newValue }
    }

    /// Scrolls no more than it takes to have the view with this id in sight, for what grows under the edge of the screen.
    public var widgetReveal: @MainActor @Sendable (String) -> Void {
        get { self[WidgetRevealKey.self] }
        set { self[WidgetRevealKey.self] = newValue }
    }

    var nWidgetSource: WidgetSource {
        get { self[WidgetSourceKey.self] }
        set { self[WidgetSourceKey.self] = newValue }
    }
}
