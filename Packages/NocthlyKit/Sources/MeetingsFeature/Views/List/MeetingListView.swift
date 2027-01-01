import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What comes next, and below it what was said before.
struct MeetingListView: View {
    let model: MeetingsModel
    @Bindable var list: MeetingListModel
    private var agenda: AgendaModel { model.agenda }
    @State private var contentHeight: CGFloat = 0
    /// Of the list of projects, while it is open.
    @State private var listHeight: CGFloat = 0

    var body: some View {
        NScreen(model.notch) {
            NSearchField(
                L("Buscar no que foi dito", "Search what was said"), text: $list.query, collapses: true,
                onMove: { list.moveSelection(by: $0) }, onSubmit: { model.openSelection() }
            )
            if model.live == nil {
                NIconButton("waveform.badge.plus", label: L("Acompanhar agora", "Assist now")) { model.ask(MeetingStartRequest()) }
            }
            NProjectStart(model.projects, notch: model.notch)
        } accessory: {
            NProjectHeading(L("Reuniões", "Meetings"), desk: model.projects, notch: model.notch) { listHeight = $0 }
        } content: {
            ZStack(alignment: .top) { content }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .nAnimation(.control, value: list.isSearching)
        }
        .fitsPanel(model.notch, height: fittingHeight)
        .onChange(of: list.projectID) {
            agenda.forget()
            Task { await list.followProject() }
        }
        .task(id: list.query) { await list.search() }
        .task { await list.followMeetings() }
        .task { await list.followCalendar() }
        .task { await list.followCalls() }
    }

    @ViewBuilder
    private var content: some View {
        if list.isSearching {
            if let results = list.results { SearchResults(model: model, list: list, results: results).transition(.opacity) }
        } else {
            VStack(spacing: 0) {
                if showsViews { AgendaBar(agenda: agenda, clock: model.clock) }
                NPages(agenda.span, depth: agenda.depth) { span in
                    if let span {
                        AgendaBoard(model: model, span: span)
                    } else if isBlank {
                        FirstMeeting(model: model, list: list)
                    } else {
                        everything
                    }
                }
            }
            .transition(.opacity)
        }
    }

    /// Without a calendar and without meetings there are no days to look at.
    private var showsViews: Bool { list.calendarAccess == .granted || !list.isEmpty && list.phase == .loaded || agenda.span != nil }

    private var everything: some View {
        ScrollViewReader { proxy in
            NScroll {
                LazyVStack(alignment: .leading, spacing: 0) {
                    NextUp(model: model, list: list)
                    HistoryList(model: model, list: list)
                }
                .padding(.horizontal, NTheme.Space.inset)
                .padding(.bottom, NTheme.Space.l)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .onChange(of: list.selection) { _, id in if let id { proxy.scrollTo(id) } }
        }
    }

    /// Nothing ahead, nothing behind and nothing going on.
    private var isBlank: Bool { list.isEmpty && list.day == nil && list.detected == nil && model.live == nil }

    /// A short list does not leave half of the panel empty.
    private var fittingHeight: CGFloat? {
        let usual = NotchLayout.size(for: .meetings(meeting: nil)).height
        if !list.isSearching, agenda.span != nil { return agenda.selected == nil ? nil : usual + AgendaBoard.detailHeight }
        guard !list.isSearching, !isBlank, list.phase != .loading, contentHeight > 0 else { return nil }
        let height = max(contentHeight, listHeight == 0 ? 0 : listHeight + 2 * NTheme.Space.m) + model.notch.headerHeight + (showsViews ? AgendaBar.height : 0)
        return height < usual ? height : nil
    }
}

/// The very first time, also of a project: how it begins, and the calendar if it is still closed.
private struct FirstMeeting: View {
    let model: MeetingsModel
    let list: MeetingListModel

    var body: some View {
        VStack(spacing: 0) {
            NEmptyState(
                model.projects.current.map { L("Nenhuma reunião em \($0.name) ainda", "No meetings in \($0.name) yet") }
                    ?? L("Entre em uma chamada e o Nocthly se oferece para acompanhar", "Join a call and Nocthly offers to assist"),
                actionTitle: L("Acompanhar agora", "Assist now")
            ) { model.ask(MeetingStartRequest()) }
            if list.needsCalendar {
                CalendarOffer(list: list).padding(.horizontal, NTheme.Space.inset).padding(.bottom, NTheme.Space.m)
            }
        }
    }
}

/// The calendar is closed to the app: what it would bring, and the way to open it.
struct CalendarOffer: View {
    let list: MeetingListModel

    var body: some View {
        HStack(spacing: NTheme.Space.m) {
            ServiceIcon(id: "calendar", name: L("Calendário", "Calendar"), size: 18).accessibilityHidden(true)
            Text(L("Veja aqui suas próximas reuniões", "See your next meetings here")).nText(.body, NTheme.textSecondary)
            Spacer(minLength: NTheme.Space.s)
            NButton(L("Permitir o Calendário", "Allow Calendar"), size: .small) { Task { await list.allowCalendar() } }
        }
        .frame(minHeight: NTheme.Space.row)
    }
}

extension NotchModel {
    /// What `NPanelHeader` takes from the top of a screen.
    var headerHeight: CGFloat { max(notchSize.height, 30) + NTheme.Space.xs }
}

extension View {
    /// Asks for the height the page needs, or the usual one.
    func fitsPanel(_ notch: NotchModel, height: CGFloat? = nil) -> some View {
        onChange(of: height, initial: true) { notch.fitPanel(height: height) }
    }
}
