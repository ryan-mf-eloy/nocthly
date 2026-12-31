import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What comes next, and below it what was said before.
struct MeetingListView: View {
    let model: MeetingsModel
    @Bindable var list: MeetingListModel
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        NScreen(model.notch, title: L("Reuniões", "Meetings")) {
            NSearchField(
                L("Buscar no que foi dito", "Search what was said"), text: $list.query, collapses: true,
                onMove: { list.moveSelection(by: $0) }, onSubmit: { model.openSelection() }
            )
            if model.live == nil {
                NIconButton("waveform.badge.plus", label: L("Acompanhar agora", "Assist now")) { model.ask(MeetingStartRequest()) }
            }
        } content: {
            ZStack(alignment: .top) { content }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .nAnimation(.control, value: list.isSearching)
        }
        .fitsPanel(model.notch, height: fittingHeight)
        .task(id: list.query) { await list.search() }
        .task { await list.followMeetings() }
        .task { await list.followCalendar() }
        .task { await list.followCalls() }
    }

    @ViewBuilder
    private var content: some View {
        if list.isSearching {
            if let results = list.results { SearchResults(model: model, list: list, results: results).transition(.opacity) }
        } else if isBlank {
            FirstMeeting(model: model, list: list).transition(.opacity)
        } else {
            everything.transition(.opacity)
        }
    }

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
        guard !list.isSearching, !isBlank, list.phase != .loading, contentHeight > 0 else { return nil }
        let height = contentHeight + model.notch.headerHeight
        return height < NotchLayout.size(for: .meetings(meeting: nil)).height ? height : nil
    }
}

/// The very first time: how it begins, and the calendar if it is still closed.
private struct FirstMeeting: View {
    let model: MeetingsModel
    let list: MeetingListModel

    var body: some View {
        VStack(spacing: 0) {
            NEmptyState(
                L("Entre em uma chamada e o Nocthly se oferece para acompanhar", "Join a call and Nocthly offers to assist"),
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
