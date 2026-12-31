import NocthlyCore
import NocthlyDesign
import SwiftUI

// MARK: - Knowledge

/// Files, folders and texts to look things up in. They can be dropped anywhere on it.
struct KnowledgePart: View {
    let model: SettingsModel
    @Bindable var personal: PersonalModel
    @State private var isTargeted = false

    var body: some View {
        Group {
            if personal.writing != nil { WritingPage(model: model, personal: personal).transition(.opacity) } else { list.transition(.opacity) }
        }
        .nAnimation(.control, value: personal.writing != nil)
        .task { await personal.followSources() }
    }

    private var list: some View {
        SettingsPage {
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                HStack(spacing: NTheme.Space.s) {
                    NButton(L("Arquivo", "File"), symbol: "doc", size: .small) { choose(.document) }
                    NButton(L("Pasta", "Folder"), symbol: "folder", size: .small) { choose(.knowledge) }
                    NButton(L("Texto", "Text"), symbol: "text.alignleft", size: .small) {
                        personal.write()
                        model.notch.write(in: .settings(.assistant))
                    }
                    Spacer(minLength: NTheme.Space.s)
                    Destination(model: model, personal: personal)
                }
                if let sources = personal.sources {
                    if sources.isEmpty {
                        NEmptyState(
                            L("Solte arquivos e pastas aqui", "Drop files and folders here"),
                            message: L("O assistente consulta quando precisa. Só o texto deles é guardado, neste Mac.",
                                       "The assistant looks things up when it needs to. Only their text is kept, on this Mac."),
                            symbol: "tray.and.arrow.down"
                        )
                    } else {
                        SettingsLines { ForEach(sources) { SourceRow(source: $0, model: model, personal: personal) } }
                    }
                }
            }
            .setting(.knowledge)
            .nAnimation(.control, value: personal.sources)
        }
        .background {
            RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous)
                .fill(NTheme.textPrimary.opacity(isTargeted ? 0.07 : 0))
                .padding(.trailing, NTheme.Space.m)
        }
        .nAnimation(.control, value: isTargeted)
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            Task { await personal.add(files) }
            return !files.isEmpty
        } isTargeted: { isTargeted = $0 }
    }

    private func choose(_ target: SettingsModel.FolderTarget) {
        personal.replacing = nil
        model.chooseFolder(for: target)
    }
}

private struct SourceRow: View {
    let source: KnowledgeSource
    let model: SettingsModel
    let personal: PersonalModel

    var body: some View {
        NRow(
            source.title, subtitle: PersonalWords.status(of: source),
            leading: {
                Image(systemName: PersonalWords.symbol(of: source.kind))
                    .font(NTheme.Fonts.symbol(14)).foregroundStyle(NTheme.textSecondary).frame(width: 20).accessibilityHidden(true)
            },
            trailing: {
                HStack(spacing: NTheme.Space.s) {
                    ProjectName(source.projectID, in: model.services.projectDesk)
                    state
                }
            },
            actions: { actions }
        )
    }

    @ViewBuilder private var actions: some View {
        if PersonalWords.isElsewhere(source) {
            NButton(L("Mostrar onde está", "Show where it is"), size: .small) {
                personal.replacing = source
                model.chooseFolder(for: source.kind == .folder ? .knowledge : .document)
            }
        }
        if source.kind == .text {
            NIconButton("pencil", label: L("Editar", "Edit")) {
                Task {
                    await personal.edit(source)
                    model.notch.write(in: .settings(.assistant))
                }
            }
        } else {
            NIconButton("arrow.clockwise", label: L("Ler de novo", "Read again")) { personal.readAgain(source) }
        }
        NIconButton("trash", label: L("Remover", "Remove")) { Task { await personal.remove(source) } }
    }

    @ViewBuilder private var state: some View {
        switch source.state {
        case .reading: NSpinner(size: 12, color: NTheme.textSecondary)
        case .failed:
            Image(systemName: "exclamationmark.triangle").font(NTheme.Fonts.symbol(12)).foregroundStyle(NTheme.warning).accessibilityHidden(true)
        case .waiting, .ready: EmptyView()
        }
    }
}

/// A text to look things up in, written or pasted. It is saved also when the panel closes.
private struct WritingPage: View {
    let model: SettingsModel
    @Bindable var personal: PersonalModel

    var body: some View {
        SettingsPage {
            VStack(alignment: .leading, spacing: NTheme.Space.m) {
                NTextField(L("Título, se quiser", "Title, if you like"), text: $personal.writing.orEmpty.title)
                NTextArea(L("Cole ou escreva aqui", "Paste or write here"), text: $personal.writing.orEmpty.text, lines: 9...9, autofocus: true)
                HStack(spacing: NTheme.Space.s) {
                    if personal.writing?.id == nil { Destination(model: model, personal: personal, isLeading: true) }
                    Spacer(minLength: 0)
                    NButton(L("Cancelar", "Cancel"), kind: .ghost, size: .small) {
                        personal.writing = nil
                        model.notch.returnKeyboard()
                    }
                    NButton(L("Guardar", "Save"), kind: .primary, size: .small) {
                        personal.keepWriting()
                        model.notch.returnKeyboard()
                    }
                    .disabled(personal.writing?.isEmpty ?? true)
                }
            }
        }
        .onDisappear { personal.keepWriting() }
    }
}

private extension Optional where Wrapped == PersonalModel.Writing {
    /// For the fields, which are only there while there is something to write in.
    var orEmpty: PersonalModel.Writing {
        get { self ?? PersonalModel.Writing() }
        set { if self != nil { self = newValue } }
    }
}

// MARK: - Glossary

/// The person's own words. One line and Return adds one; a click on it says how it sounds.
struct GlossaryPart: View {
    let model: SettingsModel
    @Bindable var personal: PersonalModel

    var body: some View {
        SettingsPage {
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                HStack(spacing: NTheme.Space.s) {
                    NTextField(L("OKR: metas do trimestre", "OKR: goals of the quarter"), text: $personal.line, symbol: "plus") { personal.addTerm() }
                        .accessibilityLabel(L("Novo termo e o que significa", "New term and what it means"))
                    if GlossaryLine(personal.line) != nil { NShortcutHint("↵").transition(.opacity) }
                    Destination(model: model, personal: personal)
                }
                if let terms = personal.terms {
                    if terms.isEmpty {
                        NEmptyState(
                            L("As palavras do seu mundo", "The words of your world"),
                            message: L("Siglas, produtos e nomes que as respostas e as transcrições precisam acertar.",
                                       "Acronyms, products and names that answers and transcripts have to get right."),
                            symbol: "character.book.closed"
                        )
                    } else {
                        SettingsLines { ForEach(terms) { row($0) } }
                    }
                }
            }
            .setting(.glossary)
            .nAnimation(.control, value: personal.terms)
            .nAnimation(.control, value: personal.open)
            .nAnimation(.control, value: personal.line.isEmpty)
        }
        .task { await personal.followTerms() }
    }

    @ViewBuilder private func row(_ term: GlossaryTerm) -> some View {
        if personal.open == term.id {
            Changing(model: model, personal: personal, projectID: term.projectID) { project in
                personal.changeTerm(term.id) { $0.projectID = project }
            } onRemove: {
                personal.remove(term)
            } content: {
                HStack(spacing: NTheme.Space.l) {
                    DraftField(L("Termo", "Term"), text: $personal.items[term: term.id].term)
                        .frame(width: 140)
                        .accessibilityLabel(L("Termo", "Term"))
                    DraftField(L("O que significa", "What it means"), text: $personal.items[term: term.id].meaning)
                        .accessibilityLabel(L("O que significa", "What it means"))
                }
                AliasEditor(aliases: $personal.items[term: term.id].sounds, name: "", kind: .sounds)
            }
        } else {
            NRow(term.term, subtitle: term.meaning, isInline: true) {
                personal.open = term.id
            } trailing: {
                ProjectName(term.projectID, in: model.services.projectDesk)
            } actions: {
                NIconButton("trash", label: L("Remover", "Remove")) { personal.remove(term) }
            }
        }
    }
}

// MARK: - Memory

/// What the assistant keeps about the person, and whether it may keep more.
struct MemoryPart: View {
    @Bindable var model: SettingsModel
    @Bindable var personal: PersonalModel

    var body: some View {
        @Bindable var settings = model.settings
        let choice = settings.settings.assistant.memory
        SettingsPage {
            SettingsLines {
                SettingsRow(L("Guardar o que descobre", "Keep what it learns"), detail: PersonalWords.consequence(of: choice)) {
                    NSegmented(
                        PersonalWords.choices.map { NOption($0, PersonalWords.name(of: $0)) }, selection: $settings.settings.assistant.memory,
                        label: SettingID.memory.title
                    )
                }
                .setting(.memory)
                if let memories = personal.memories {
                    if memories.isEmpty {
                        if choice != .off {
                            NEmptyState(
                                L("Nada guardado ainda", "Nothing kept yet"),
                                message: L("Diga em uma conversa: lembre que prefiro reuniões de manhã.", "Say in a conversation: remember that I prefer meetings in the morning."),
                                symbol: "bookmark"
                            )
                        }
                    } else {
                        ForEach(memories) { row($0) }.opacity(choice == .off ? 0.5 : 1)
                    }
                }
            }
            .nAnimation(.control, value: choice)
            .nAnimation(.control, value: personal.memories)
            .nAnimation(.control, value: personal.open)
        }
        .task { await personal.followMemories() }
    }

    @ViewBuilder private func row(_ memory: Memory) -> some View {
        if personal.open == memory.id {
            Changing(model: model, personal: personal, projectID: memory.projectID) { project in
                personal.changeMemory(memory.id) { $0.projectID = project }
            } onRemove: {
                personal.remove(memory)
            } content: {
                DraftArea(L("Algo sobre você", "Something about you"), text: $personal.items[memory: memory.id].text, lines: 1...6, autofocus: true)
            }
        } else {
            NRow(memory.text) {
                personal.open = memory.id
                model.notch.write(in: .settings(.assistant))
            } trailing: {
                ProjectName(memory.projectID, in: model.services.projectDesk)
            } actions: {
                NIconButton("trash", label: L("Esquecer", "Forget")) { personal.remove(memory) }
            }
        }
    }
}

// MARK: - Pieces

/// Where what is added now counts. Nothing at all while there are no projects.
private struct Destination: View {
    let model: SettingsModel
    @Bindable var personal: PersonalModel
    /// The side of the page it is on. Its words line up with what is above and below, and not its background.
    var isLeading = false

    var body: some View {
        let selected = personal.writing?.projectID ?? personal.projectID
        NProjectChip(model.services.projectDesk, selected: selected, none: PlaceWords.everywhere, alignment: isLeading ? .leading : .trailing) { project in
            personal.projectID = project
            personal.writing?.projectID = project
        }
        .padding(isLeading ? .leading : .trailing, isLeading ? -6 : -9)
        .nTooltip(L("Onde vale o que você adicionar", "Where what you add counts"))
    }
}

/// One thing of a list, open to be changed. What is typed is saved by itself.
private struct Changing<Content: View>: View {
    let model: SettingsModel
    let personal: PersonalModel
    let projectID: UUID?
    let onMove: @MainActor (UUID?) -> Void
    let onRemove: @MainActor () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            content
            HStack(spacing: NTheme.Space.s) {
                NProjectChip(model.services.projectDesk, selected: projectID, none: PlaceWords.everywhere, onSelect: onMove).padding(.leading, -6)
                Spacer(minLength: 0)
                NIconButton("trash", label: L("Remover", "Remove"), action: onRemove)
                NButton(L("Pronto", "Done"), size: .small) {
                    personal.open = nil
                    model.notch.returnKeyboard()
                }
            }
        }
        .padding(.vertical, NTheme.Space.m)
        .transition(.opacity)
    }
}

/// The project of a line, when it only counts in one.
private struct ProjectName: View {
    private let project: Project?

    init(_ id: UUID?, in desk: ProjectDesk) { project = desk.project(id) }

    var body: some View {
        if let project {
            HStack(spacing: 3) {
                NProjectMark(project, size: 10)
                Text(project.name).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

private enum PlaceWords {
    static var everywhere: String { L("Vale para tudo", "For everything") }
}
