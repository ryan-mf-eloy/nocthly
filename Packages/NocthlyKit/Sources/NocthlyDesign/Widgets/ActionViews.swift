import Accessibility
import NocthlyCore
import SwiftUI

/// What can be done to the one thing in view: the likeliest at hand, the rest in a menu. A click turns the same place into the
/// confirmation, then into the work, then into what came of it.
struct ActionPanel: View {
    let thing: String?
    /// Those its state leaves open.
    let actions: [WidgetAction]
    /// What the widget calls it.
    let title: String
    var url: URL?
    /// Where nothing else around it leads to the service.
    var leadsOut = false
    let onOpen: (URL) -> Void
    @Environment(\.widgetDesk) private var desk
    @Environment(\.nWidgetSource) private var source
    @Environment(\.widgetReveal) private var reveal

    var body: some View {
        if let desk, let thing {
            let place = source.place(of: thing), actions = desk.actions(actions), deed = desk.lastDeed(at: place, since: source.date), draft = desk.drafts[place]
            if draft != nil || !actions.isEmpty || deed != nil {
                VStack(alignment: .leading, spacing: 0) {
                    if let draft {
                        ConfirmView(draft: draft, url: url, onOpen: onOpen, onConfirm: { desk.confirm(place) }, onLeave: { desk.leave(place) })
                            .id(Self.id(of: draft, at: place))
                            .task {
                                // Once it has its height.
                                await Task.yield()
                                reveal(Self.id(of: draft, at: place))
                            }
                            .transition(.opacity.combined(with: .offset(y: 4)))
                    } else {
                        ActionBar(actions: actions, deed: deed, url: leadsOut ? url : nil, onOpen: onOpen) {
                            desk.open($0, at: place, title: title, serviceID: source.serviceID)
                        }
                        .transition(.opacity)
                    }
                }
                .nAnimation(.route, value: draft?.action.id)
                .onChange(of: deed?.id) {
                    guard let deed else { return }
                    AccessibilityNotification.Announcement(WidgetActionText.result(deed, serviceID: source.serviceID)).post()
                }
            }
        }
    }
}

extension ActionPanel {
    private static func id(of draft: WidgetActionDraft, at place: WidgetDesk.Place) -> String { "\(place.card)/\(place.thing)/\(draft.action.id)" }

    init(row: WidgetModel.Row, leadsOut: Bool = false, onOpen: @escaping (URL) -> Void) {
        self.init(thing: row.thing, actions: row.openActions, title: row.title, url: row.url, leadsOut: leadsOut, onOpen: onOpen)
    }
}

private struct ActionBar: View {
    let actions: [WidgetAction]
    let deed: WidgetDeed?
    let url: URL?
    let onOpen: (URL) -> Void
    let onChoose: @MainActor (WidgetAction) -> Void
    @Environment(\.nWidgetSource) private var source

    var body: some View {
        let (atHand, more) = WidgetActionText.split(actions)
        HStack(spacing: 6) {
            if let deed { FitWidth(maximum: 260) { DeedLabel(deed: deed) }.padding(.trailing, NTheme.Space.xs) }
            ForEach(atHand) { action in
                NButton(label(action), symbol: WidgetActionText.symbol(action.kind), size: .small) { onChoose(action) }
                    .fixedSize()
                    .keyboardZone(action.startsWriting)
            }
            if !more.isEmpty {
                NMenu(icon: "ellipsis", label: L("Mais ações", "More actions"), items: more.map { action in
                    NMenuItem(label(action), symbol: WidgetActionText.symbol(action.kind), startsWriting: action.startsWriting) { onChoose(action) }
                }, alignment: .leading)
            }
            if let url, LinkPolicy.allows(url) {
                Spacer(minLength: 0)
                NIconButton("arrow.up.right", label: L("Abrir no \(source.name)", "Open in \(source.name)")) { onOpen(url) }
            }
        }
        .frame(minHeight: NTheme.minimumTarget)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Ações", "Actions"))
    }

    private func label(_ action: WidgetAction) -> String { WidgetActionText.label(action.kind, serviceID: source.serviceID) }
}

/// What the person did here last.
struct DeedLabel: View {
    let deed: WidgetDeed
    @Environment(\.nWidgetSource) private var source

    var body: some View {
        HStack(spacing: 6) {
            NCheckmark(size: 13).accessibilityHidden(true)
            Text(WidgetActionText.result(deed, serviceID: source.serviceID)).nText(.label, NTheme.textPrimary).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .id(deed.id)
    }
}

/// What will happen, to what and as whom, with what is left to say. What goes to the service is told, never only what it called itself.
private struct ConfirmView: View {
    @Bindable var draft: WidgetActionDraft
    let url: URL?
    let onOpen: (URL) -> Void
    let onConfirm: @MainActor () -> Void
    let onLeave: @MainActor () -> Void
    @State private var isWriting: Bool
    @Environment(\.widgetDesk) private var desk
    @Environment(\.nWidgetSource) private var source
    @Environment(\.nReturnKeyboard) private var returnKeyboard

    init(
        draft: WidgetActionDraft, url: URL?, onOpen: @escaping (URL) -> Void, onConfirm: @escaping @MainActor () -> Void,
        onLeave: @escaping @MainActor () -> Void
    ) {
        self.draft = draft
        self.url = url
        self.onOpen = onOpen
        self.onConfirm = onConfirm
        self.onLeave = onLeave
        _isWriting = State(initialValue: draft.action.startsWriting && draft.stage != .working)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            head
            if case .failed(let reason, _) = draft.stage { problem(reason).transition(.opacity) }
            input.disabled(draft.stage == .working)
            buttons
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
        .nAnimation(.control, value: draft.stage)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Confirmar", "Confirm"))
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(draft.sentence)
                .nText(.title, NTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 6) {
                ServiceIcon(id: source.serviceID, name: source.name, size: 13).accessibilityHidden(true)
                // The logo says which service it is. Whose account it is may be out of sight by now.
                Text(([source.account ?? source.name] + WidgetActionText.facts(draft.action)).joined(separator: " · "))
                    .nText(.caption, NTheme.textSecondary)
                    .lineLimit(2)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(([source.name, source.account].compactMap(\.self) + WidgetActionText.facts(draft.action)).joined(separator: ", "))
        }
    }

    private func problem(_ reason: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.circle").font(NTheme.Fonts.symbol(12)).foregroundStyle(NTheme.danger).accessibilityHidden(true)
            Text(reason).nText(.body, NTheme.textPrimary).lineLimit(4).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .onAppear { AccessibilityNotification.Announcement(reason).post() }
    }

    // MARK: What is left to say

    @ViewBuilder private var input: some View {
        switch draft.action.input {
        case .text?:
            NTextArea(
                WidgetActionText.placeholder(draft.action.kind), text: $draft.text, lines: draft.action.startsWriting ? 2...7 : 1...7, isFocused: $isWriting,
                onKey: { key in
                    guard key == .escape else { return false }
                    leave()
                    return true
                },
                onSubmit: { confirm() }
            )
        case .choice(_, let options)?:
            if draft.stage == .asking {
                AskingMark().frame(height: 28).padding(.leading, 2)
            } else if options.count > 1 {
                choices(options.map { NOption($0.id, WidgetActionText.choice($0, for: draft.action.kind)) })
            } else if let only = options.first {
                Text(WidgetActionText.choice(only, for: draft.action.kind)).nText(.body, NTheme.textSecondary)
            }
        case nil: EmptyView()
        }
    }

    /// All in sight when they are few.
    @ViewBuilder
    private func choices(_ options: [NOption<String>]) -> some View {
        let label = WidgetActionText.label(draft.action.kind, serviceID: source.serviceID)
        if options.count <= 5, options.map(\.title.count).reduce(0, +) <= 64 {
            NSegmented(options, selection: $draft.chosen, label: label)
        } else {
            NPicker(options, selection: $draft.chosen, label: label, placeholder: L("Escolha", "Choose"))
        }
    }

    // MARK: Buttons

    private var buttons: some View {
        HStack(spacing: NTheme.Space.s) {
            if showsConfirm {
                NButton(confirmation, kind: .primary, isLoading: draft.stage == .working) { confirm() }
                    .disabled(!draft.canGo && draft.stage != .working)
            }
            let isWaiting = [.working, .asking].contains(draft.stage) && desk?.isWaiting(draft) == true
            if isWaiting {
                Text(L("Falta permitir, logo abaixo", "Waiting for your approval below")).nText(.caption, NTheme.textSecondary).transition(.opacity)
            }
            if draft.stage != .working {
                if draft.stage == .asking, !isChoice, !isWaiting { AskingMark() }
                if case .failed = draft.stage, let url, LinkPolicy.allows(url) {
                    NButton(L("Abrir no \(source.name)", "Open in \(source.name)"), symbol: "arrow.up.right", kind: .secondary) { onOpen(url) }
                }
                NButton(L("Voltar", "Back"), kind: .ghost) { leave() }
            }
        }
    }

    private var isChoice: Bool { if case .choice? = draft.action.input { true } else { false } }

    /// What cannot end in another way is not offered again.
    private var showsConfirm: Bool { if case .failed(_, canRetry: false) = draft.stage { false } else { true } }

    private var confirmation: String { if case .failed = draft.stage { L("Tentar de novo", "Try again") } else { draft.confirmation } }

    private func confirm() {
        guard draft.canGo else { return }
        onConfirm()
        // It is on its way: the keys go back to the app in front.
        if case .text? = draft.action.input { returnKeyboard() }
    }

    private func leave() {
        onLeave()
        if case .text? = draft.action.input { returnKeyboard() }
    }
}

/// Most services answer before anybody would notice.
private struct AskingMark: View {
    @State private var isShown = false

    var body: some View {
        NSpinner(size: 14, color: NTheme.textSecondary)
            .opacity(isShown ? 1 : 0)
            .nAnimation(.control, value: isShown)
            .task {
                try? await Task.sleep(for: .milliseconds(300))
                isShown = !Task.isCancelled
            }
    }
}

// MARK: - In a list

/// A row of a list whose thing can be acted on opens where it is, with the way out to the service inside. The others are links.
struct ActionRow<Content: View>: View {
    let row: WidgetModel.Row
    let label: String
    var showsDivider = false
    var alignment: VerticalAlignment = .center
    var padding: CGFloat = 6
    /// Where the words of the row begin.
    var inset: CGFloat = 0
    let onOpen: (URL) -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.widgetDesk) private var desk
    @Environment(\.nWidgetSource) private var source

    var body: some View {
        if let desk, let place, !desk.actions(row.openActions).isEmpty || desk.drafts[place] != nil || desk.lastDeed(at: place, since: source.date) != nil {
            let isOpen = desk.unfolded.contains(place)
            // A task shows by its state what was done to it. A mail or a page has nothing that would.
            let done = isOpen || row.issue != nil ? nil : desk.lastDeed(at: place, since: source.date)
            VStack(alignment: .leading, spacing: 0) {
                StatefulButton { desk.toggle(place) } label: {
                    content().padding(.vertical, padding).frame(maxWidth: .infinity, minHeight: NTheme.Space.row, alignment: .leading)
                } surface: { label, state in
                    HStack(alignment: alignment, spacing: 0) {
                        label
                        if let done {
                            Image(systemName: WidgetActionText.symbol(done.action.kind))
                                .font(NTheme.Fonts.symbol(11))
                                .foregroundStyle(NTheme.textSecondary)
                                .padding(.leading, NTheme.Space.s)
                                .padding(.top, alignment == .top ? padding + 3 : 0)
                                .accessibilityHidden(true)
                        }
                        Image(systemName: "chevron.right")
                            .font(NTheme.Fonts.symbol(9, weight: .semibold))
                            .foregroundStyle(state.isHovered || isOpen ? NTheme.textSecondary : NTheme.textTertiary)
                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                            .frame(width: 18, alignment: .trailing)
                            .padding(.top, alignment == .top ? padding + 5 : 0)
                            .accessibilityHidden(true)
                    }
                    .background { shape.fill(NTheme.textPrimary.opacity(state.isPressed ? 0.11 : state.isHovered ? 0.07 : 0)).padding(.horizontal, -NRowMetrics.bleed) }
                    .contentShape(Rectangle())
                    .focusRing(state.isFocused, in: shape)
                    .nAnimation(.press, value: state)
                }
                .accessibilityLabel(label)
                .accessibilityValue(done.map { WidgetActionText.result($0, serviceID: source.serviceID) } ?? "")
                .accessibilityHint(isOpen ? L("Recolhe as ações", "Hides the actions") : L("Mostra o que dá para fazer", "Shows what can be done"))
                if isOpen {
                    ActionPanel(row: row, leadsOut: true, onOpen: onOpen)
                        .padding(.leading, inset)
                        .padding(.top, 2)
                        .padding(.bottom, NTheme.Space.m)
                        .transition(.opacity.combined(with: .offset(y: -6)))
                }
            }
            .overlay(alignment: .bottom) { if showsDivider { NDivider() } }
            .nAnimation(.route, value: isOpen)
            .nAnimation(.route, value: desk.drafts[place]?.action.id)
        } else {
            LinkRow(url: row.url, label: label, showsDivider: showsDivider, alignment: alignment, padding: padding, onOpen: onOpen, content: content)
        }
    }

    private var place: WidgetDesk.Place? { row.thing.map(source.place) }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }
}

// MARK: - Under the agenda

/// The invitations among the events, each with its answers. On the line there is no room for them.
struct InvitationList: View {
    let events: [CalendarEvent]
    let onOpen: (URL) -> Void
    @Environment(\.widgetDesk) private var desk
    @Environment(\.nWidgetSource) private var source
    @Environment(\.nFixedNow) private var fixedNow

    var body: some View {
        let asking = events.filter(isAsking)
        if !asking.isEmpty {
            let format = WidgetFormat(now: fixedNow ?? Date())
            GrowingList(asking, limit: 3) { event, _, isFollowed in
                Invitation(event: event, format: format, onOpen: onOpen)
                    .padding(.vertical, 6)
                    .overlay(alignment: .bottom) { if isFollowed { NDivider() } }
            }
        }
    }

    /// Once answered, it only stays where it was answered, or when it is what was asked about.
    private func isAsking(_ event: CalendarEvent) -> Bool {
        guard let desk else { return false }
        let place = source.place(of: event.id)
        if desk.drafts[place] != nil || desk.lastDeed(at: place, since: source.date) != nil { return true }
        return (event.reply == .pending || events.count == 1) && !desk.actions(event.openActions).isEmpty
    }
}

private struct Invitation: View {
    let event: CalendarEvent
    let format: WidgetFormat
    let onOpen: (URL) -> Void
    @Environment(\.widgetDesk) private var desk
    @Environment(\.nWidgetSource) private var source

    var body: some View {
        let draft = desk?.drafts[source.place(of: event.id)]
        Group {
            if draft == nil {
                HStack(spacing: NTheme.Space.m) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(event.title).nText(.label, NTheme.textPrimary).lineLimit(1)
                        Text(support).nText(.caption, NTheme.textSecondary).monospacedDigit().lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 0)
                    panel.fixedSize()
                }
            } else {
                panel
            }
        }
        .nAnimation(.route, value: draft?.action.id)
    }

    private var panel: some View {
        ActionPanel(thing: event.id, actions: event.openActions, title: event.title, url: event.url, onOpen: onOpen)
    }

    private var support: String {
        let isToday = format.calendar.isDate(event.start, inSameDayAs: format.now)
        let time = event.isAllDay ? L("dia inteiro", "all day") : format.hours(from: event.start, to: event.end)
        // What was just answered is said beside it.
        let isAnswered = desk?.lastDeed(at: source.place(of: event.id), since: source.date) != nil
        return [isAnswered ? nil : event.reply.map(WidgetActionText.reply), isToday ? nil : format.heading(ofDay: event.start), time].compactMap(\.self).joined(separator: " · ")
    }
}
