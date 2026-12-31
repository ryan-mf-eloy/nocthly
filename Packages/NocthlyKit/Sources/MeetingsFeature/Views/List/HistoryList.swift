import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Meetings of before, a line each.
struct HistoryList: View {
    let model: MeetingsModel
    let list: MeetingListModel

    var body: some View {
        switch list.phase {
        case .loading: EmptyView()
        case .failed(let message):
            NBanner(
                L("As reuniões anteriores não abriram", "Earlier meetings did not open"), message: message, kind: .danger,
                actionTitle: L("Tentar de novo", "Try again")
            ) { Task { await list.loadMeetings() } }
        case .loaded:
            ForEach(list.groups) { group in
                NSectionHeader(group.title).padding(.top, NTheme.Space.s).padding(.bottom, 2)
                ForEach(Array(group.meetings.enumerated()), id: \.element.id) { index, meeting in
                    HistoryRow(model: model, list: list, meeting: meeting, showsDivider: index < group.meetings.count - 1)
                        .staggeredAppear(index: index)
                        .id(meeting.id)
                }
            }
        }
    }
}

nonisolated enum HistoryGrid {
    /// "yesterday" and "10:42 AM" fit.
    static let when: CGFloat = 58
    static let number: CGFloat = 74
}

private struct HistoryRow: View {
    private struct Reading: Hashable {
        var id: UUID
        var turn: Int
    }

    let model: MeetingsModel
    let list: MeetingListModel
    let meeting: Meeting
    let showsDivider: Bool
    @State private var isMoving = false

    var body: some View {
        let facts = list.facts[meeting.id]
        NRow(
            MeetingText.title(of: meeting), isSelected: list.selection == meeting.id, showsDivider: showsDivider, action: { model.open(meeting.id) }
        ) {
            HStack(spacing: NTheme.Space.s) {
                WhenLabel(meeting: meeting, clock: model.clock)
                if list.hasLinked { EventSign(meeting: meeting, clock: model.clock) }
            }
        } trailing: {
            HStack(spacing: NTheme.Space.m) {
                let people = facts?.people ?? meeting.attendees
                if !people.isEmpty { NAvatarStack(people, side: 18, limit: 3) }
                Text(MeetingDigest.telling(facts, of: meeting)).font(NTheme.Fonts.number(11, weight: .regular))
                    .foregroundStyle(facts.map { $0.openTasks > 0 } == true ? NTheme.textPrimary : NTheme.textSecondary)
                    .contentTransition(.opacity)
                    .frame(width: HistoryGrid.number, alignment: .trailing)
                NProjectDot(model.project(of: meeting), in: model.projects)
            }
        } actions: {
            if model.projects.hasProjects { NIconButton("folder", label: moving) { isMoving = true } }
            NIconButton("trash", label: L("Apagar reunião", "Delete meeting")) { model.delete(meeting) }
        }
        .nProjectMenu(isPresented: $isMoving, model.projects, selected: meeting.projectID) { model.move(meeting, to: $0) }
        .accessibilityActions { if model.projects.hasProjects { Button(moving) { isMoving = true } } }
        .nAnimation(.control, value: facts)
        .task(id: Reading(id: meeting.id, turn: list.factsTurn)) { await list.loadFacts(of: meeting.id) }
    }

    private var moving: String { L("Mover para um projeto", "Move to a project") }
}

/// The colour of the calendar it was in, or only an outline.
private struct EventSign: View {
    let meeting: Meeting
    let clock: MeetingsClock

    var body: some View {
        let words = meeting.event.map { event in
            [
                event.title == meeting.title ? "" : event.title, NEventText.hours(event.start, event.end, in: clock.calendar), event.calendarName,
            ].filter { !$0.isEmpty }.joined(separator: " · ")
        } ?? NEventText.none
        NEventMark(meeting.event?.colorHex).nTooltip(words).accessibilityElement().accessibilityLabel(words)
    }
}

private struct WhenLabel: View {
    let meeting: Meeting
    let clock: MeetingsClock

    var body: some View {
        Text(MeetingText.when(meeting.startedAt, clock: clock))
            .font(NTheme.Fonts.number(11, weight: .regular)).foregroundStyle(NTheme.textSecondary)
            .lineLimit(1)
            .frame(width: HistoryGrid.when, alignment: .leading)
            .accessibilityLabel(MeetingText.moment(of: meeting, clock: clock))
    }
}

/// Meetings that answer a search, with what was said. Each passage opens at its minute.
struct SearchResults: View {
    let model: MeetingsModel
    let list: MeetingListModel
    let results: [MeetingSearchResult]

    var body: some View {
        if results.isEmpty {
            NEmptyState(L("Nada com “\(list.query)”", "Nothing with “\(list.query)”"), symbol: "magnifyingglass")
        } else {
            ScrollViewReader { proxy in
                NScroll {
                    LazyVStack(alignment: .leading, spacing: NTheme.Space.m) {
                        ForEach(results) { result in
                            SearchResultRows(model: model, list: list, result: result).id(result.id)
                        }
                    }
                    .padding(.horizontal, NTheme.Space.inset)
                    .padding(.vertical, NTheme.Space.m)
                }
                .onChange(of: list.selection) { _, id in if let id { proxy.scrollTo(id) } }
            }
        }
    }
}

private struct SearchResultRows: View {
    let model: MeetingsModel
    let list: MeetingListModel
    let result: MeetingSearchResult

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NRow(
                attributed: HighlightedText.make(MeetingText.title(of: result.meeting), query: list.query), isSelected: list.selection == result.id,
                action: open
            ) {
                WhenLabel(meeting: result.meeting, clock: model.clock)
            } trailing: {
                NProjectDot(model.project(of: result.meeting), in: model.projects)
            }
            ForEach(result.moments) { moment in
                QuietButton(action: { model.open(result.id, at: moment.start, query: list.query) }) { passage(moment, isHovered: $0) }
            }
            if result.hiddenCount > 0 {
                Text(L("mais \(result.hiddenCount)", "\(result.hiddenCount) more")).nText(.caption, NTheme.textTertiary)
                    .padding(.leading, HistoryGrid.when + NTheme.Space.m)
                    .padding(.top, 2)
            }
        }
    }

    private func passage(_ moment: TranscriptSegment, isHovered: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.m) {
            Text(MeetingText.stamp(moment.start)).font(NTheme.Fonts.number(11, weight: .regular)).foregroundStyle(NTheme.accentText)
                .frame(width: HistoryGrid.when, alignment: .leading)
            Text(HighlightedText.make(SearchHighlight.snippet(of: moment.text, around: list.query), query: list.query))
                .nText(.body, isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                .lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .frame(minHeight: NTheme.minimumTarget)
        .accessibilityElement(children: .combine)
    }

    private func open() {
        if let first = result.moments.first { model.open(result.id, at: first.start, query: list.query) } else { model.open(result.id) }
    }
}
