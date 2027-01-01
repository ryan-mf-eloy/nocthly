import NocthlyCore
import NocthlyDesign
import SwiftUI

/// One line on the panel: what goes along, the text, what the answer can reach, which model answers, and the button that
/// sends or stops.
struct ComposerView: View {
    @Bindable var thread: AssistantThread
    let session: AssistantSession
    @Bindable private var attacher: Attacher
    private let onFailure: @MainActor (any Error) -> Void
    @State private var isFocused = false
    @State private var isPickerOpen: Bool

    init(
        thread: AssistantThread, session: AssistantSession, opensPicker: Bool = false,
        onFailure: @escaping @MainActor (any Error) -> Void
    ) {
        self.thread = thread
        self.session = session
        attacher = session.attacher
        self.onFailure = onFailure
        _isPickerOpen = State(initialValue: opensPicker)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let problem = attacher.problem { banner(problem).padding(.horizontal, NTheme.Space.inset).padding(.bottom, NTheme.Space.s) }
            if NDictationNote.isNeeded(for: session.dictation) {
                NDictationNote(session.dictation, in: session.services, notch: session.notch)
                    .padding(.horizontal, NTheme.Space.inset).padding(.bottom, NTheme.Space.s)
            }
            NDivider().padding(.horizontal, NTheme.Space.inset)
            VStack(alignment: .leading, spacing: NTheme.Space.xs) {
                if thread.isEditing { editing.transition(.opacity) }
                if attachmentCount > 0 { attachments.transition(.opacity) }
                line
            }
            // The drawing of the button at the start lines up with the text above.
            .padding(.horizontal, NTheme.Space.inset - 6)
            .padding(.top, NTheme.Space.s)
            .padding(.bottom, NTheme.Space.m)
            .overlay(alignment: .top) {
                // A line that the list stands on.
                Color.clear.frame(height: 0).overlay(alignment: .bottomLeading) {
                    if !session.mentions.items.isEmpty {
                        MentionList(model: session.mentions) { choose($0) }
                            .padding(.leading, NTheme.Space.inset + 24)
                            .padding(.bottom, NTheme.Space.xs)
                            .transition(.opacity.combined(with: .offset(y: 6)))
                    }
                }
            }
        }
        .task(id: Lookup(query: session.mentions.field.query, project: thread.projectID)) { await session.mentions.look(in: thread.projectID) }
        .onDisappear { session.mentions.close() }
        .nAnimation(.control, value: session.mentions.items.isEmpty)
        .onChange(of: thread.isEditing) { isFocused = true }
        .nAnimation(.control, value: attachmentCount)
        .nAnimation(.control, value: thread.isEditing)
        .nAnimation(.control, value: attacher.problem == nil)
        .nAnimation(.control, value: NDictationNote.isNeeded(for: session.dictation))
        .task { await attacher.refreshWindows() }
        .onChange(of: session.models.answering, initial: true) { attacher.prepare(thread) }
        .onChange(of: thread.isEditing) { attacher.prepare(thread) }
        .nConfirm(
            isPresented: $attacher.confirmsPicker,
            title: L("Abrir a janela de arquivos?", "Open the file window?"),
            message: L("Ela é do macOS e aparece se você estiver compartilhando a tela.", "It belongs to macOS and shows if you are sharing your screen."),
            confirmTitle: L("Abrir", "Open")
        ) { Task { await attacher.openPicker(for: thread) } }
    }

    private struct Lookup: Hashable {
        var query: String?
        var project: UUID?
    }

    private func choose(_ reference: MessageReference) {
        let mention = thread.draft.mention(reference)
        session.mentions.close()
        if !session.mentions.field.insert(mention) { thread.draft.text += mention + " " }
    }

    private var attachmentCount: Int { thread.draft.images.count + thread.draft.files.count + thread.draft.notes.count }

    // MARK: The line

    private static let height: CGFloat = 30

    private var line: some View {
        HStack(alignment: .bottom, spacing: NTheme.Space.s) {
            attach.frame(height: Self.height)
            NTextArea(
                placeholder, text: $thread.draft.text, lines: 1...6, style: .reading, isBordered: false, autofocus: true, isFocused: $isFocused,
                voice: session.dictation, mentionField: session.mentions.field,
                mentions: thread.draft.references.map { NMention($0.mention, iconID: $0.iconID, name: $0.name) },
                onPasteImage: { thread.draft.images.append(AttachedImage(ImageAttachment(data: $0, mimeType: "image/png"))) },
                onFiles: { attacher.add($0, to: thread) }, onKey: { use($0) }, onSubmit: { if let chosen = session.mentions.chosen { choose(chosen) } else { send() } }
            )
            .padding(.vertical, 6)
            project.frame(height: Self.height)
            if session.models.canAnswer { ModelButton(models: session.models, notch: session.notch, isOpen: $isPickerOpen).frame(height: Self.height) }
            NDictationButton(session.dictation).frame(height: Self.height)
            NIconButton(
                thread.isRunning ? "stop.fill" : "arrow.up", label: thread.isRunning ? L("Parar", "Stop") : L("Enviar", "Send"),
                kind: !thread.isRunning && thread.draft.canSend ? .primary : .surface, side: Self.height
            ) { if thread.isRunning { thread.stop() } else { send() } }
                .disabled(!thread.isRunning && !thread.draft.canSend)
                // This one has a surface, which is then what lines up.
                .padding(.trailing, 6)
        }
    }

    /// The project of this conversation, which the one in use does not change.
    private var project: some View {
        NProjectChip(
            session.services.projectDesk, selected: thread.projectID, none: L("Tudo", "Everything"), alignment: .trailing
        ) { id in
            Task { do { try await thread.move(to: id) } catch { onFailure(error) } }
        }
    }

    private func send() {
        guard thread.draft.canSend, !thread.isRunning else { return }
        thread.submit()
        // It is on its way: the keys go back to the app in front.
        session.notch.returnKeyboard()
    }

    private func use(_ key: NFieldKey) -> Bool {
        let mentions = session.mentions
        if !mentions.items.isEmpty {
            switch key {
            case .up: mentions.move(by: -1)
            case .down: mentions.move(by: 1)
            case .tab, .optionReturn: if let chosen = mentions.chosen { choose(chosen) }
            case .escape:
                mentions.field.dismiss()
                mentions.close()
            }
            return true
        }
        guard key == .escape, thread.isEditing else { return false }
        session.cancelEditing(thread)
        return true
    }

    private var placeholder: String {
        if thread.isEditing { return L("Reescreva a pergunta", "Rewrite the question") }
        return thread.isEmpty ? L("Pergunte, ou @ para citar algo", "Ask, or @ to point to something") : L("Continuar", "Reply")
    }

    @ViewBuilder private var attach: some View {
        if attacher.isBusy {
            NSpinner(size: 13, color: NTheme.textSecondary).frame(width: NTheme.minimumTarget, height: NTheme.minimumTarget)
        } else {
            NMenu(icon: "plus", label: L("Anexar", "Attach"), items: attachItems, width: 260, alignment: .leading)
                .onHover { if $0 { Task { await attacher.refreshWindows() } } }
        }
    }

    private var attachItems: [NMenuItem] {
        var items = attacher.takesFiles
            ? [NMenuItem(L("Arquivos", "Files"), symbol: "doc") { Task { await attacher.chooseFiles(for: thread) } }]
            : []
        items.append(NMenuItem(L("Citar nota, reunião, serviço…", "Mention a note, a meeting, a service…"), symbol: "at") { session.mentions.field.begin() })
        items += [
            NMenuItem(L("Tela inteira", "Whole screen"), symbol: "display") {
                guard let display = Attacher.currentDisplay else { return }
                Task { await attacher.capture(.display(id: display), for: thread) }
            },
        ]
        if !attacher.windows.isEmpty {
            items += [.separator, .header(L("Janelas", "Windows"))]
            items += attacher.windows.map { window in
                NMenuItem(window.title, symbol: "macwindow", detail: window.appName) {
                    Task { await attacher.capture(.window(id: window.id), for: thread) }
                }
            }
        }
        return items
    }

    // MARK: Above the line

    private var editing: some View {
        HStack(spacing: NTheme.Space.s) {
            Image(systemName: "pencil").font(NTheme.Fonts.symbol(12)).foregroundStyle(NTheme.textSecondary)
                .frame(width: NTheme.minimumTarget)
                .accessibilityHidden(true)
            Text(L("Editando a pergunta", "Editing the question")).nText(.caption, NTheme.textSecondary)
            Spacer(minLength: 0)
            NButton(L("Cancelar", "Cancel"), kind: .ghost, size: .small) { session.cancelEditing(thread) }
        }
    }

    private var attachments: some View {
        let support = session.models.support, whole = support.whole(thread.draft.files.map(\.file))
        return VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            NScroll(.horizontal, showsIndicator: false) {
                HStack(spacing: NTheme.Space.m) {
                    ForEach(thread.draft.images) { image in
                        ImageThumbnail(image, side: 44) { thread.draft.images.removeAll { $0.id == image.id } }
                    }
                    ForEach(thread.draft.files) { entry in
                        DraftFileView(
                            entry: entry, note: whole.contains(entry.id) ? nil : entry.note(for: support), attachments: session.services.attachments
                        ) { attacher.remove(entry.id, from: thread) }
                    }
                    ForEach(thread.draft.notes, id: \.self) { note in
                        ContextChip(note: note) { thread.draft.notes.removeAll { $0 == note } }
                    }
                }
                // Room for the buttons on the corners.
                .padding(.top, NTheme.Space.s)
                .padding(.trailing, NTheme.Space.s)
                .padding(.leading, 6)
            }
            .fixedSize(horizontal: false, vertical: true)
            if thread.draft.hasPictures, !session.models.seesImages {
                Button { isPickerOpen = true } label: {
                    Text(L("\(session.models.title) não vê imagens. Escolha outro modelo.", "\(session.models.title) cannot see images. Choose another model."))
                        .nText(.caption, NTheme.warning)
                        .lineLimit(1)
                        .frame(minHeight: NTheme.minimumTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.leading, 6)
            }
        }
    }

    private func banner(_ problem: Attacher.Problem) -> some View {
        switch problem {
        case .noPermission:
            NBanner(
                L("O macOS ainda não deixa ver a tela", "macOS does not allow seeing the screen yet"), kind: .warning,
                actionTitle: L("Permitir", "Allow"), action: { Task { await attacher.openPermission() } }, onClose: { attacher.problem = nil }
            )
        case .failed(let message):
            NBanner(L("A imagem não foi anexada", "The image was not attached"), message: message, kind: .warning, onClose: { attacher.problem = nil })
        case .tooMany:
            NBanner(
                L("Até \(Attacher.limit) arquivos por pergunta", "Up to \(Attacher.limit) files per question"), kind: .warning,
                onClose: { attacher.problem = nil }
            )
        }
    }
}

/// Who answers and with how much effort, and the picker it opens.
private struct ModelButton: View {
    @Bindable var models: ModelChoices
    let notch: NotchModel
    @Binding var isOpen: Bool

    var body: some View {
        NModelChip(model: models.current, effort: models.effort, isOpen: isOpen) { isOpen.toggle() }
            .nPopover(isPresented: $isOpen, alignment: .trailing) {
                NModelPicker(
                    providers: models.providers, selection: $models.selection, effort: $models.effort,
                    models: { await models.models(of: $0) },
                    onConnect: { _ in
                        isOpen = false
                        notch.send(.open(.settings(.ai)))
                    }
                )
            }
    }
}

/// A file that goes with the question: a picture as it looks, and anything else by its name.
private struct DraftFileView: View {
    let entry: DraftFile
    /// What the model in use gets of it, when that is not all.
    let note: String?
    let attachments: (any AttachmentsRepository)?
    let onRemove: @MainActor () -> Void

    var body: some View {
        if entry.file.kind == .image, entry.goesAlong {
            ImageThumbnail(entry.file, in: attachments, side: 44, onRemove: onRemove)
        } else {
            NFileChip(entry.file.name, kind: entry.file.kind, detail: detail, status: status, onRemove: onRemove)
        }
    }

    private var status: NFileChip.Status {
        switch entry.state {
        case .adding, .reading: .busy
        case .ready: .still
        case .unreadable, .refused: .problem
        }
    }

    private var detail: String {
        switch entry.state {
        case .adding: L("Copiando", "Copying")
        case .reading: L("Lendo", "Reading")
        case .ready: [entry.file.measure, note].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
        case .unreadable(let reason), .refused(let reason): reason
        }
    }
}

/// Something another screen sent along with the question.
private struct ContextChip: View {
    let note: String
    let onRemove: @MainActor () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "text.alignleft").font(NTheme.Fonts.symbol(11)).foregroundStyle(NTheme.textSecondary).accessibilityHidden(true)
            Text(ComposerDraft.chipTitle(of: note)).nText(.caption, NTheme.textPrimary).lineLimit(1).padding(.leading, NTheme.Space.xs)
            Button(action: onRemove) {
                Image(systemName: "xmark").font(NTheme.Fonts.symbol(9)).foregroundStyle(NTheme.textSecondary)
                    .frame(width: NTheme.minimumTarget, height: NTheme.minimumTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Remover contexto", "Remove context"))
        }
        .padding(.leading, NTheme.Space.m)
        .frame(height: NTheme.minimumTarget)
        .background(NTheme.surface, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Contexto: ", "Context: ") + ComposerDraft.chipTitle(of: note))
    }
}
