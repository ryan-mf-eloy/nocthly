import NocthlyCore
import NocthlyDesign
import SwiftUI

/// A finished meeting: what it was about first, what came out of it beside, and everything that was said and shown one
/// click away in the same place.
struct PastMeetingView: View {
    let model: MeetingsModel
    @Bindable var past: PastMeetingModel

    var body: some View {
        NScreen(model.notch, back: way) {
            if canSearch {
                NSearchField(
                    L("Buscar na transcrição", "Search the transcript"), text: $past.query, collapses: true,
                    onMove: { past.moveMatch(by: $0) }, onSubmit: { past.moveMatch(by: 1) }
                )
                .transition(.opacity)
            }
            if past.isEditing {
                NButton(L("Concluir", "Done"), kind: .primary, size: .small) { Task { await past.finishEditing() } }
                    .nHeaderEdge()
                    .transition(.opacity)
            } else if let meeting = past.meeting {
                NMenu(icon: "ellipsis", label: L("Mais ações", "More actions"), items: items(for: meeting))
            }
        } content: {
            ZStack {
                if past.shots.current != nil {
                    ShotViewer(shots: past.shots) { past.go(to: $0) }.transition(.floating)
                } else {
                    content.transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .nAnimation(.route, value: past.shots.place)
        }
        .nAnimation(.control, value: canSearch)
        .fitsPanel(model.notch)
        .task { await past.follow() }
        .task { await past.followNotes() }
        .onDisappear { Task { await past.saveDraft() } }
    }

    private var canSearch: Bool { past.tab == .transcript && !past.rows.isEmpty && !past.isEditing && past.shots.current == nil }

    /// Out of the image first, then out of the meeting.
    private var way: NBack {
        past.shots.current == nil
            ? NBack(L("Reuniões", "Meetings")) { model.back() }
            : NBack(L("Reunião", "Meeting")) { past.shots.stepBack() }
    }

    @ViewBuilder
    private var content: some View {
        switch past.phase {
        case .loading: DelayedAppear { NSpinner(size: 20) }
        case .missing:
            NEmptyState(
                L("Esta reunião não existe mais", "This meeting no longer exists"),
                actionTitle: L("Ver reuniões", "See meetings"), action: { model.back() }
            )
        case .failed(let message):
            NEmptyState(
                L("A reunião não abriu", "The meeting did not open"), message: message, symbol: "exclamationmark.triangle",
                actionTitle: L("Tentar de novo", "Try again"), action: { Task { await past.load() } }
            )
        case .loaded:
            VStack(spacing: 0) {
                PastTitle(model: model, past: past)
                PastPage(model: model, past: past)
                if !past.isEditing, !past.rows.isEmpty {
                    AskLine(
                        notch: model.notch, model: past.ask, showsHistory: showsHistory, hasHistory: !past.history.isEmpty,
                        suggestion: L("O que ficou para mim?", "What do I need to do?")
                    )
                    .padding(.top, NTheme.Space.s)
                    .transition(.opacity)
                }
            }
            .nAnimation(.control, value: past.isEditing)
        }
    }

    private var showsHistory: Binding<Bool> { $past.showsHistory }

    private func items(for meeting: Meeting) -> [NMenuItem] {
        var items: [NMenuItem] = []
        if past.hasSummary {
            items.append(NMenuItem(L("Copiar resumo", "Copy summary"), symbol: "doc.on.doc") { past.copySummary() })
        }
        items.append(NMenuItem(L("Copiar tudo em Markdown", "Copy everything as Markdown"), symbol: "doc.plaintext") { past.copyDocument(clock: model.clock) })
        if let noteID = past.noteID {
            items.append(NMenuItem(L("Abrir a nota", "Open the note"), symbol: "note.text") { model.notch.send(.open(.notes(note: noteID))) })
        }
        items.append(.separator)
        if past.hasSummary {
            items.append(NMenuItem(L("Editar resumo", "Edit summary"), symbol: "pencil", isEnabled: !past.isSummarizing) { past.beginEditing() })
        }
        if !past.rows.isEmpty {
            let title = past.hasSummary ? L("Refazer o resumo", "Rewrite the summary") : L("Escrever o resumo", "Write the summary")
            items.append(NMenuItem(title, symbol: "sparkles", isEnabled: !past.isSummarizing) {
                past.tab = .summary
                Task { await past.summarize() }
            })
        }
        items.append(.separator)
        if model.projects.hasProjects {
            items += NProject.menu(model.projects, selected: meeting.projectID) { model.move(meeting, to: $0) }
            items.append(.separator)
        }
        items.append(NMenuItem(L("Apagar reunião", "Delete meeting"), symbol: "trash", isDestructive: true) { model.delete(meeting) })
        return items
    }
}

/// The name of the meeting, when and with whom, and the parts it has.
private struct PastTitle: View {
    let model: MeetingsModel
    @Bindable var past: PastMeetingModel

    var body: some View {
        HStack(alignment: .bottom, spacing: NTheme.Space.m) {
            if let meeting = past.meeting {
                VStack(alignment: .leading, spacing: 0) {
                    EditableTitle(title: MeetingText.title(of: meeting)) { title in Task { await past.rename(title) } }
                    HStack(spacing: NTheme.Space.s) {
                        if let service = CallService.id(of: meeting) { ServiceIcon(id: service, name: meeting.appName, size: 12) }
                        // Gets its room first. A stack halves what is left, which cut the name of the project with room to spare.
                        Text(MeetingText.moment(of: meeting, clock: model.clock)).nText(.caption, NTheme.textSecondary).lineLimit(1)
                            .layoutPriority(2)
                        NEventChip(
                            meeting.event, beside: MeetingText.title(of: meeting), at: meeting.startedAt, in: model.services,
                            calendar: model.clock.calendar, maximum: 160
                        ) { event in Task { await past.link(to: event) } }
                            // The line is lower than a button.
                            .padding(.vertical, -4)
                            .layoutPriority(1)
                        if !past.people.isEmpty {
                            NAvatarStack(past.people, side: 16, limit: 5).nTooltip(past.people.joined(separator: ", "))
                        }
                        if model.projects.project(meeting.projectID) != nil {
                            NProjectChip(model.projects, selected: meeting.projectID, maximum: 160) { model.move(meeting, to: $0) }
                                .padding(.vertical, -4)
                                // After the moment and before the people, or each would get an equal part of the line.
                                .layoutPriority(1)
                                .transition(.opacity)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 18, alignment: .leading)
                }
                // Before the space beside it, or the name of the project is cut while there is room for it.
                .layoutPriority(1)
            }
            Spacer(minLength: 0)
            if !past.isEditing { parts.transition(.opacity) }
        }
        .padding(.horizontal, NTheme.Space.inset)
        .padding(.top, NTheme.Space.s)
        .padding(.bottom, NTheme.Space.s)
        .nAnimation(.control, value: past.tab)
    }

    private var parts: some View {
        HStack(spacing: NTheme.Space.xs) {
            if past.tab == .transcript, !past.query.trimmingCharacters(in: .whitespaces).isEmpty { MatchSteps(past: past).transition(.opacity) }
            NSegmented(tabs, selection: $past.tab, label: L("Parte da reunião", "Part of the meeting")).fixedSize()
        }
    }

    private var tabs: [NOption<PastMeetingModel.Tab>] {
        var tabs = [NOption(PastMeetingModel.Tab.summary, L("Resumo", "Summary")), NOption(.transcript, L("Transcrição", "Transcript"))]
        if !past.shots.all.isEmpty { tabs.append(NOption(.images, L("Imagens", "Images"))) }
        return tabs
    }
}

/// Which of the matches is on screen, and the way to the others.
private struct MatchSteps: View {
    let past: PastMeetingModel

    var body: some View {
        HStack(spacing: 0) {
            Text(count).font(NTheme.Fonts.number(11, weight: .regular)).foregroundStyle(NTheme.textSecondary).fixedSize()
                .padding(.trailing, NTheme.Space.xs)
            NIconButton("chevron.up", label: L("Resultado anterior", "Previous match")) { past.moveMatch(by: -1) }.disabled(past.matches.isEmpty)
            NIconButton("chevron.down", label: L("Próximo resultado", "Next match")) { past.moveMatch(by: 1) }.disabled(past.matches.isEmpty)
        }
    }

    private var count: String {
        guard let current = past.currentMatch else { return L("nada", "none") }
        return "\(current + 1)/\(past.matches.count)"
    }
}
