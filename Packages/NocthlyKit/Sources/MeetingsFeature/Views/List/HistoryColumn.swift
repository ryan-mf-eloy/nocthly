import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Past meetings and the search over them.
struct HistoryColumn: View {
    let model: MeetingsModel
    @Bindable var list: MeetingListModel

    var body: some View {
        VStack(spacing: NTheme.Space.s) {
            if !list.isEmpty || list.isSearching {
                NSearchField(
                    L("Buscar em títulos e transcrições", "Search titles and transcripts"), text: $list.query, autofocus: true,
                    onMove: { list.moveSelection(by: $0) }, onSubmit: { model.openSelection() }
                )
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .task(id: list.query) { await list.search() }
    }

    @ViewBuilder
    private var content: some View {
        if let results = list.results {
            if results.isEmpty { nothingFound } else { SearchResultList(model: model, results: results, query: list.query, selection: list.selection) }
        } else {
            switch list.phase {
            case .loading: DelayedAppear { RowPlaceholders() }
            case .failed(let message):
                NBanner(
                    L("Não foi possível abrir suas reuniões", "Your meetings could not be opened"), message: message, kind: .danger,
                    actionTitle: L("Tentar de novo", "Try again")
                ) { Task { await list.loadMeetings() } }
            case .loaded: if list.isEmpty { nothingYet } else { DayList(model: model, list: list) }
            }
        }
    }

    private var nothingYet: some View {
        NEmptyState(
            L("Nenhuma reunião ainda", "No meetings yet"),
            message: L(
                "Quando uma chamada começar, o Nocthly pergunta se deve acompanhar. Depois, o resumo e a transcrição ficam aqui.",
                "When a call starts, Nocthly asks whether to assist. Afterwards, the summary and the transcript stay here."
            )
        )
    }

    private var nothingFound: some View {
        NEmptyState(
            L("Nada encontrado", "Nothing found"),
            message: L("Tente outra palavra do título ou algo que alguém disse.", "Try another word from the title or something someone said."),
            symbol: "magnifyingglass"
        )
    }
}

private struct DayList: View {
    let model: MeetingsModel
    let list: MeetingListModel

    var body: some View {
        ScrollViewReader { proxy in
            NScroll {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(list.days) { day in
                        NSectionHeader(day.title).padding(.horizontal, NTheme.Space.m - 2).padding(.top, NTheme.Space.s)
                        ForEach(day.meetings) { meeting in
                            MeetingRow(meeting: meeting, isSelected: meeting.id == list.selection, clock: model.clock) {
                                model.open(meeting.id)
                            } onDelete: {
                                model.delete(meeting)
                            }
                            .id(meeting.id)
                        }
                    }
                }
                .padding(.bottom, NTheme.Space.l)
            }
            .onChange(of: list.selection) { _, id in if let id { proxy.scrollTo(id) } }
            .nAnimation(.control, value: list.days)
        }
    }
}

private struct MeetingRow: View {
    let meeting: Meeting
    let isSelected: Bool
    let clock: MeetingsClock
    let onOpen: @MainActor () -> Void
    let onDelete: @MainActor () -> Void

    var body: some View {
        NRow(MeetingText.title(of: meeting), subtitle: subtitle, isSelected: isSelected, showsDivider: true, action: onOpen) {
            MeetingAppIcon(appName: meeting.appName)
        } trailing: {
            VStack(alignment: .trailing, spacing: 2) {
                Text([MeetingText.time(meeting.startedAt, clock: clock), MeetingText.duration(of: meeting)].compactMap(\.self).joined(separator: " · "))
                    .font(NTheme.Fonts.number(11, weight: .regular))
                Text(MeetingText.appName(of: meeting)).font(NTheme.Fonts.caption)
            }
            .lineLimit(1)
            .fixedSize()
        } actions: {
            NIconButton("trash", label: L("Apagar reunião", "Delete meeting"), action: onDelete)
        }
        .accessibilityAction(named: L("Apagar reunião", "Delete meeting"), onDelete)
    }

    private var subtitle: String {
        if let line = MeetingText.firstLine(ofSummary: meeting.summary) { return line }
        return meeting.attendees.isEmpty ? L("Sem resumo", "No summary") : meeting.attendees.joined(separator: ", ")
    }
}

private struct SearchResultList: View {
    let model: MeetingsModel
    let results: [MeetingSearchResult]
    let query: String
    let selection: UUID?

    var body: some View {
        ScrollViewReader { proxy in
            NScroll {
                LazyVStack(alignment: .leading, spacing: NTheme.Space.xs) {
                    ForEach(results) { result in
                        SearchResultRow(model: model, result: result, query: query, isSelected: result.id == selection).id(result.id)
                    }
                }
                .padding(.bottom, NTheme.Space.l)
            }
            .onChange(of: selection) { _, id in if let id { proxy.scrollTo(id) } }
        }
    }
}

/// The meeting, and below it what was said with the searched words. Each moment opens at its minute.
private struct SearchResultRow: View {
    let model: MeetingsModel
    let result: MeetingSearchResult
    let query: String
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            QuietButton(cornerRadius: NTheme.Radius.control, action: open) { _ in
                HStack(spacing: NTheme.Space.m - 2) {
                    MeetingAppIcon(appName: result.meeting.appName)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(HighlightedText.make(MeetingText.title(of: result.meeting), query: query)).font(NTheme.Fonts.label).lineLimit(1)
                        Text(details).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 34)
            }
            ForEach(result.moments) { moment in
                QuietButton(action: { model.open(result.id, at: moment.start, query: query) }) { isHovered in momentLine(moment, isHovered: isHovered) }
            }
            if result.hiddenCount > 0 {
                Text(L("Mais \(result.hiddenCount) na transcrição", "\(result.hiddenCount) more in the transcript"))
                    .font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
                    .padding(.leading, 36 + 46)
            }
        }
        .padding(.horizontal, NTheme.Space.m - 2)
        .padding(.vertical, 6)
        .background(isSelected ? NTheme.surfaceActive : .clear, in: RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous))
    }

    private func momentLine(_ moment: TranscriptSegment, isHovered: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.s) {
            Text(MeetingText.stamp(moment.start)).font(NTheme.Fonts.number(11)).foregroundStyle(NTheme.accentText)
                .frame(width: 38, alignment: .trailing)
            Text(HighlightedText.make(SearchHighlight.snippet(of: moment.text, around: query), query: query))
                .font(NTheme.Fonts.body).foregroundStyle(isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                .lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.leading, 36)
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        "\(MeetingText.day(result.meeting.startedAt, clock: model.clock)) · \(MeetingText.appName(of: result.meeting))"
    }

    private func open() {
        if let first = result.moments.first { model.open(result.id, at: first.start, query: query) } else { model.open(result.id) }
    }
}

/// Where the rows will be. Still, because it is on screen for an instant.
private struct RowPlaceholders: View {
    var body: some View {
        VStack(spacing: NTheme.Space.m) {
            ForEach(0..<5) { index in
                HStack(spacing: NTheme.Space.m) {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(NTheme.surface).frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 6) {
                        Capsule().fill(NTheme.surfaceActive).frame(width: index.isMultiple(of: 2) ? 170 : 220, height: 9)
                        Capsule().fill(NTheme.surface).frame(width: index.isMultiple(of: 2) ? 290 : 240, height: 7)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.top, NTheme.Space.m)
        .padding(.horizontal, NTheme.Space.m - 2)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement()
        .accessibilityLabel(L("Abrindo reuniões", "Opening meetings"))
    }
}
