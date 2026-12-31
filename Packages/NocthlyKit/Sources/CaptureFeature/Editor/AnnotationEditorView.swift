import AppKit
import NocthlyCapture
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Marks up a capture. The same view fills the panel of the notch and the floating window.
struct AnnotationEditorView: View {
    enum Placement: Hashable {
        /// Under the camera housing, whose height the first row takes.
        case panel(notchHeight: CGFloat)
        case window
    }

    @Bindable var model: AnnotationEditorModel
    let placement: Placement
    /// Moves the editing from the panel to a window of its own.
    var onOpenWindow: (@MainActor () -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            EditorHeader(model: model, placement: placement, onOpenWindow: onOpenWindow)
            EditorStage(model: model)
            EditorToolbar(model: model, isRoomy: placement == .window)
                .frame(height: EditorMetrics.toolbarHeight)
                .padding(.bottom, 6)
        }
        .background { if placement == .window { NTheme.panel } }
        .ignoresSafeArea(edges: placement == .window ? .all : [])
        .background { if placement == .window { WindowButtonsHider() } }
        .task { await model.load() }
        .nToast($model.toast)
        .nConfirm(
            isPresented: $model.isConfirmingClose,
            title: L("Descartar as alterações?", "Discard your changes?"),
            message: L("A captura fica como foi salva da última vez.", "The capture stays as it was last saved."),
            confirmTitle: L("Descartar", "Discard"), cancelTitle: L("Continuar editando", "Keep editing"), isDestructive: true
        ) { model.discardAndClose() }
        .onChange(of: model.isConfirmingClose) { _, isAsking in if !isAsking { model.onFocus() } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Editor de captura", "Capture editor"))
    }
}

/// Title on the left, ways out on the right. Nothing in the middle: in the panel the camera is there.
private struct EditorHeader: View {
    let model: AnnotationEditorModel
    let placement: AnnotationEditorView.Placement
    let onOpenWindow: (@MainActor () -> Void)?

    var body: some View {
        HStack(spacing: NTheme.Space.s) {
            NIconButton(isWindow ? "xmark" : "chevron.left", label: isWindow ? L("Fechar", "Close") : L("Voltar", "Back")) {
                model.requestClose()
            }
            title
            Spacer(minLength: isWindow ? NTheme.Space.l : 200)
            if model.phase == .ready { actions }
        }
        .padding(.leading, isWindow ? NTheme.Space.s : NTheme.Space.m)
        .padding(.trailing, isWindow ? NTheme.Space.m : NTheme.Space.l)
        .frame(height: height)
    }

    private var title: some View {
        HStack(spacing: 6) {
            Text(CaptureText.moment(model.item.createdAt))
                .font(NTheme.Fonts.headline)
                .foregroundStyle(NTheme.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
            if model.isDirty {
                Circle().fill(NTheme.accent).frame(width: 6, height: 6)
                    .accessibilityLabel(L("Alterações não salvas", "Unsaved changes"))
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
        .nAnimation(.control, value: model.isDirty)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var actions: some View {
        HStack(spacing: 2) {
            NIconButton("arrow.uturn.backward", label: L("Desfazer (⌘Z)", "Undo (⌘Z)")) { model.undo() }
                .disabled(!model.document.canUndo)
            NIconButton("arrow.uturn.forward", label: L("Refazer (⇧⌘Z)", "Redo (⇧⌘Z)")) { model.redo() }
                .disabled(!model.document.canRedo)
            if isWindow { shortcuts }
            EditorMenu(model: model, onOpenWindow: onOpenWindow, isWindow: isWindow)
            NIconButton("doc.on.doc", label: L("Copiar imagem (⌘C)", "Copy image (⌘C)"), isLoading: model.work == .copying) {
                model.run { await $0.copy() }
            }
            NButton(L("Salvar", "Save"), kind: .primary, size: .small, isLoading: model.work == .saving) {
                model.run { await $0.save() }
            }
            .disabled(!model.differsFromFile)
            .padding(.leading, 6)
        }
    }

    /// A window has room for what the panel keeps in the menu.
    @ViewBuilder private var shortcuts: some View {
        Rectangle().fill(NTheme.line).frame(width: 1, height: 16).padding(.horizontal, 6)
        NIconButton("sparkles", label: L("Perguntar ao assistente", "Ask the assistant"), isLoading: model.work == .sending) {
            model.run { await $0.askAssistant() }
        }
        NIconButton("text.viewfinder", label: L("Copiar texto da imagem", "Copy text from the image")) {
            model.run { await $0.readText() }
        }
    }

    private var isWindow: Bool { placement == .window }

    private var height: CGFloat {
        switch placement {
        case .panel(let notchHeight): max(notchHeight, 32)
        case .window: EditorMetrics.windowHeader
        }
    }
}

/// Everything that is not needed at a glance.
private struct EditorMenu: View {
    let model: AnnotationEditorModel
    let onOpenWindow: (@MainActor () -> Void)?
    let isWindow: Bool

    var body: some View {
        NMenu(items, label: L("Mais opções", "More options"), width: 250, alignment: .trailing) { isOpen in
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(NTheme.textPrimary.opacity(isOpen ? 1 : 0.78))
                .frame(width: 28, height: 28)
                .background(isOpen ? NTheme.surfaceActive : .clear, in: Circle())
                .onChange(of: isOpen) { _, isOpen in if !isOpen { model.onFocus() } }
        }
        .task { await model.loadRecentNotes() }
    }

    private var items: [NMenuItem] {
        var items = [
            NMenuItem(L("Salvar como cópia", "Save as copy"), symbol: "plus.square.on.square", shortcut: "⇧⌘S") {
                model.run { await $0.saveCopy() }
            },
            NMenuItem(L("Mostrar no Finder", "Show in Finder"), symbol: "folder") { [services = model.services, item = model.item] in
                services.system.revealInFinder(item.fileURL)
            },
        ]
        if let onOpenWindow {
            items.append(NMenuItem(L("Abrir em uma janela", "Open in a window"), symbol: "macwindow", action: onOpenWindow))
        }
        if !isWindow {
            items += [
                .separator,
                NMenuItem(L("Perguntar ao assistente", "Ask the assistant"), symbol: "sparkles") { model.run { await $0.askAssistant() } },
                NMenuItem(L("Copiar texto da imagem", "Copy text from the image"), symbol: "text.viewfinder") {
                    model.run { await $0.readText() }
                },
            ]
        }
        items += [
            .header(L("Anexar a uma nota", "Add to a note")),
            NMenuItem(L("Nova nota", "New note"), symbol: "square.and.pencil") { model.run { await $0.attach(toNote: nil) } },
        ]
        items += model.recentNotes.prefix(isWindow ? 4 : 3).map { note in
            NMenuItem(note.title, symbol: "note.text") { model.run { await $0.attach(toNote: note.id) } }
        }
        return items
    }
}

/// The canvas and what floats over it.
private struct EditorStage: View {
    let model: AnnotationEditorModel

    var body: some View {
        ZStack {
            switch model.phase {
            case .loading:
                NSpinner(size: 20).accessibilityLabel(L("Abrindo a captura", "Opening the capture"))
            case .failed(let message):
                NEmptyState(
                    L("Não deu para abrir a captura", "The capture could not be opened"), message: message,
                    symbol: "photo.badge.exclamationmark", actionTitle: L("Tentar de novo", "Try again")
                ) { model.run { await $0.load() } }
            case .ready:
                AnnotationCanvas(model: model)
                    .overlay(alignment: .bottomLeading) { ZoomBadge(model: model).padding(NTheme.Space.m) }
                    .overlay(alignment: .bottomTrailing) { DragBadge(model: model).padding(NTheme.Space.m) }
                    .overlay(alignment: .topTrailing) { TextPreviewCard(model: model).padding(NTheme.Space.m) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }
}

private struct ZoomBadge: View {
    let model: AnnotationEditorModel

    var body: some View {
        Button { model.viewport.isFitting ? model.toggleZoom(around: center) : model.zoomToFit() } label: {
            Text("\(model.viewport.percent)%")
                .font(NTheme.Fonts.number(11))
                .foregroundStyle(NTheme.textPrimary.opacity(0.8))
                .frame(minWidth: 44, minHeight: 28)
                .background(NTheme.panel.opacity(0.72), in: Capsule())
                .overlay { Capsule().strokeBorder(NTheme.line) }
                .contentShape(Capsule())
        }
        .buttonStyle(FadingPress())
        .nTooltip(L("Ajustar ao espaço (⌘0)", "Fit to the space (⌘0)"))
        .accessibilityLabel(L("Zoom", "Zoom"))
        .accessibilityValue("\(model.viewport.percent)%")
        .accessibilityAdjustableAction { model.zoom(by: $0 == .increment ? 1.25 : 0.8) }
    }

    private var center: CGPoint {
        CGPoint(x: model.viewport.container.width / 2, y: model.viewport.container.height / 2)
    }
}

/// Drags the finished image into another app.
private struct DragBadge: View {
    let model: AnnotationEditorModel

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "hand.draw").imageScale(.small)
            Text(L("Arrastar", "Drag"))
        }
        .font(NTheme.Fonts.captionStrong)
        .foregroundStyle(NTheme.textPrimary.opacity(0.8))
        .padding(.horizontal, NTheme.Space.m)
        .frame(minHeight: 28)
        .background(NTheme.panel.opacity(0.72), in: Capsule())
        .overlay { Capsule().strokeBorder(NTheme.line) }
        .accessibilityHidden(true)
        .overlay {
            FileDragSource(label: L("Arrastar a imagem para outro app", "Drag the image into another app")) { [weak model] in
                await model?.fileToDrag()
            }
        }
        .nTooltip(L("Arraste para outro app", "Drag into another app"))
    }
}

/// The words found in the image, to be checked before they are copied.
private struct TextPreviewCard: View {
    @Bindable var model: AnnotationEditorModel

    var body: some View {
        ZStack {
            if let preview = model.preview {
                card(preview).transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .nAnimation(.control, value: model.preview)
    }

    private func card(_ preview: AnnotationEditorModel.TextPreview) -> some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            NSectionHeader(L("Texto da imagem", "Text in the image")) {
                NIconButton("xmark", label: L("Fechar", "Close")) {
                    model.closePreview()
                    model.onFocus()
                }
            }
            switch preview {
            case .reading:
                HStack(spacing: NTheme.Space.s) {
                    NSpinner(size: 14)
                    Text(L("Lendo a imagem…", "Reading the image…")).foregroundStyle(NTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, minHeight: 72)
            case .failed(let message):
                Text(message).foregroundStyle(NTheme.textSecondary).padding(.bottom, NTheme.Space.s)
            case .found where model.foundText.isEmpty:
                Text(L("Não encontrei texto nesta imagem.", "I found no text in this image."))
                    .foregroundStyle(NTheme.textSecondary).padding(.bottom, NTheme.Space.s)
            case .found:
                NTextArea("", text: $model.foundText, lines: 3...8)
                NButton(L("Copiar texto", "Copy text"), kind: .primary, size: .small, fillsWidth: true) {
                    model.copyFoundText()
                    model.onFocus()
                }
            }
        }
        .font(NTheme.Fonts.body)
        .padding(NTheme.Space.m)
        .frame(width: 270, alignment: .leading)
        .background(NTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous).strokeBorder(NTheme.line) }
        .shadow(color: .black.opacity(0.5), radius: 18, y: 8)
        .accessibilityElement(children: .contain)
    }
}

struct FadingPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1).animation(NMotion.hover, value: configuration.isPressed)
    }
}

/// The editor asks before closing, which the system button cannot do. Its own button takes the same place.
private struct WindowButtonsHider: NSViewRepresentable {
    func makeNSView(context: Context) -> HiderView { HiderView() }
    func updateNSView(_ view: HiderView, context: Context) {}

    final class HiderView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.standardWindowButton(.closeButton)?.isHidden = true
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
