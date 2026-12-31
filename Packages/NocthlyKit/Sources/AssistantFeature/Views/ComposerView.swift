import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The field, what goes along with it, and which model answers.
struct ComposerView: View {
    @Bindable var thread: AssistantThread
    let session: AssistantSession
    @Bindable var attacher: ImageAttacher
    @State private var isFocused = false

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            if let problem = attacher.problem { banner(problem) }
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                if thread.isEditing { editing }
                if !thread.draft.notes.isEmpty || !thread.draft.images.isEmpty { attachments }
                NTextArea(
                    placeholder, text: $thread.draft.text, lines: 1...6, isBordered: false, autofocus: true, isFocused: $isFocused,
                    onPasteImage: { thread.draft.images.append(AttachedImage(ImageAttachment(data: $0, mimeType: "image/png"))) },
                    onSubmit: { thread.submit() }
                )
                .padding(.horizontal, NTheme.Space.xs)
                .padding(.top, NTheme.Space.xs)
                toolbar
            }
            .padding(NTheme.Space.s)
            .background(NTheme.surface, in: shape)
            .overlay { shape.strokeBorder(isFocused ? NTheme.textTertiary : NTheme.line) }
            .animation(NMotion.hover, value: isFocused)
        }
        .onExitCommand(perform: thread.isEditing ? { thread.endEditing() } : nil)
        .onChange(of: thread.isEditing) { isFocused = true }
        .nAnimation(.control, value: thread.draft.images.count + thread.draft.notes.count)
        .nAnimation(.control, value: thread.isEditing)
        .task { await attacher.refreshWindows() }
        .nConfirm(
            isPresented: $attacher.confirmsPicker,
            title: L("Abrir a janela de arquivos?", "Open the file window?"),
            message: L("Ela é do macOS e aparece se você estiver compartilhando a tela.", "It belongs to macOS and shows if you are sharing your screen."),
            confirmTitle: L("Abrir", "Open")
        ) { Task { await attacher.openPicker(for: thread) } }
    }

    private var placeholder: String {
        if thread.isEditing { return L("Reescreva a pergunta", "Rewrite the question") }
        return thread.turns.isEmpty ? L("Pergunte qualquer coisa", "Ask anything") : L("Continue a conversa", "Continue the conversation")
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous) }

    // MARK: Above the text

    private var editing: some View {
        HStack(spacing: NTheme.Space.s) {
            Image(systemName: "pencil").imageScale(.small)
            Text(L("Editando a última pergunta", "Editing the last question"))
            Spacer(minLength: 0)
            NButton(L("Cancelar", "Cancel"), kind: .ghost, size: .small) { thread.endEditing() }
        }
        .font(NTheme.Fonts.caption)
        .foregroundStyle(NTheme.textSecondary)
        .padding(.leading, NTheme.Space.xs)
        .frame(height: 24)
    }

    private var attachments: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            NScroll(.horizontal, showsIndicator: false) {
                HStack(spacing: NTheme.Space.s) {
                    ForEach(thread.draft.images) { image in
                        ImageThumbnail(image: image, side: 44) { thread.draft.images.removeAll { $0.id == image.id } }
                    }
                    ForEach(thread.draft.notes, id: \.self) { note in
                        ContextChip(note: note) { thread.draft.notes.removeAll { $0 == note } }
                    }
                }
                // Room for the buttons on the corners.
                .padding(.top, 6)
                .padding(.trailing, 6)
                .padding(.leading, NTheme.Space.xs)
            }
            .fixedSize(horizontal: false, vertical: true)
            if !thread.draft.images.isEmpty, !session.models.seesImages {
                Text(L("\(session.models.title) não vê imagens. Escolha outro modelo.", "\(session.models.title) cannot see images. Choose another model."))
                    .font(NTheme.Fonts.caption)
                    .foregroundStyle(NTheme.warning)
                    .lineLimit(1)
                    .padding(.leading, NTheme.Space.xs)
            }
        }
    }

    private func banner(_ problem: ImageAttacher.Problem) -> some View {
        switch problem {
        case .noPermission:
            NBanner(
                L("O macOS ainda não deixa ver a tela", "macOS does not allow seeing the screen yet"), kind: .warning,
                actionTitle: L("Permitir", "Allow"), action: { Task { await attacher.openPermission() } }, onClose: { attacher.problem = nil }
            )
        case .failed(let message):
            NBanner(L("A imagem não foi anexada", "The image was not attached"), message: message, kind: .warning, onClose: { attacher.problem = nil })
        }
    }

    // MARK: Below the text

    private var toolbar: some View {
        HStack(spacing: NTheme.Space.xs) {
            if attacher.isBusy {
                NSpinner(size: 13, color: NTheme.textSecondary).frame(width: 28, height: 28)
            } else {
                NMenu(icon: "plus", label: L("Anexar imagem", "Attach an image"), items: attachItems, width: 260, alignment: .leading)
                    .onHover { if $0 { Task { await attacher.refreshWindows() } } }
            }
            ModelMenu(models: session.models) { session.notch.send(.open(.settings(.ai))) }
            Spacer(minLength: NTheme.Space.s)
            if thread.isRunning {
                NIconButton("stop.fill", label: L("Parar", "Stop"), kind: .primary, side: 30) { thread.stop() }
                    .nTooltip(L("Parar ⌘.", "Stop ⌘."))
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
            } else {
                NIconButton("arrow.up", label: L("Enviar", "Send"), kind: .primary, side: 30) { thread.submit() }
                    .disabled(!thread.draft.canSend)
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
            }
        }
        .nAnimation(.control, value: thread.isRunning)
    }

    private var attachItems: [NMenuItem] {
        var items = [
            NMenuItem(L("Escolher imagem…", "Choose an image…"), symbol: "photo") { Task { await attacher.chooseFile(for: thread) } },
            NMenuItem(L("Tela inteira", "Whole screen"), symbol: "display") {
                guard let display = ImageAttacher.currentDisplay else { return }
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
}

/// Something another screen sent along with the question.
private struct ContextChip: View {
    let note: String
    let onRemove: @MainActor () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "text.alignleft").imageScale(.small).foregroundStyle(NTheme.textSecondary)
            Text(ComposerDraft.chipTitle(of: note)).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textPrimary).lineLimit(1)
                .padding(.leading, NTheme.Space.xs)
            NIconButton("xmark", label: L("Remover contexto", "Remove context"), action: onRemove).scaleEffect(0.8)
        }
        .padding(.leading, NTheme.Space.m)
        .frame(height: 28)
        .background(NTheme.surfaceActive, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Contexto: ", "Context: ") + ComposerDraft.chipTitle(of: note))
    }
}

private struct ModelMenu: View {
    let models: ModelChoices
    let onSetUp: @MainActor () -> Void

    var body: some View {
        NMenu(items, label: L("Modelo", "Model"), width: 260) { isOpen in
            HStack(spacing: 5) {
                Text(models.title).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
            .font(NTheme.Fonts.caption)
            .foregroundStyle(isOpen ? NTheme.textPrimary : NTheme.textSecondary)
            .padding(.horizontal, NTheme.Space.s)
            .frame(maxWidth: 240, minHeight: 28, alignment: .leading)
            .fixedSize()
            .background(isOpen ? NTheme.surfaceActive : .clear, in: Capsule())
        }
        .accessibilityValue(models.title)
    }

    private var items: [NMenuItem] {
        var items = [
            NMenuItem(
                L("Automático", "Automatic"), detail: L("O Nocthly escolhe entre as IAs prontas", "Nocthly picks among the AIs that are ready"),
                isSelected: models.selection == nil
            ) { models.selection = nil },
        ]
        if let groups = models.groups {
            for group in groups {
                items.append(.header(group.backend.displayName))
                items += group.models.map { model in
                    NMenuItem(model.name, isSelected: models.selection == model.ref) { models.selection = model.ref }
                }
            }
        } else {
            items.append(NMenuItem(L("Procurando modelos…", "Looking for models…"), isEnabled: false) {})
        }
        items += [.separator, NMenuItem(L("Configurar IAs", "Set up AIs"), symbol: "gearshape", action: onSetUp)]
        return items
    }
}
