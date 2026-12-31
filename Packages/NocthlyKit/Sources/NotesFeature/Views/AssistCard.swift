import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The AI box: what to do, the text while it is written, and what to do with it. The note only changes from its two
/// accept buttons.
struct AssistCard: View {
    @Bindable var assist: NoteAssist
    let onAskAssistant: @MainActor () -> Void
    let onOpenSettings: @MainActor () -> Void
    let onClose: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            header
            switch assist.stage {
            case .closed:
                EmptyView()
            case .asking:
                AssistQuestion(assist: assist, onAskAssistant: onAskAssistant)
            case .writing:
                AssistPreview(text: assist.output, isWriting: true)
                NButton(L("Parar", "Stop"), symbol: "stop.fill", size: .small) { assist.interrupt() }
            case .ready(let result):
                AssistPreview(text: result.output, isWriting: false)
                if result.isSuspiciouslyShort { shortWarning }
                AssistAnswer(assist: assist, result: result, onDiscard: onClose)
            case .failed(let message, let needsSettings):
                problem(message, needsSettings: needsSettings)
            case .unavailable:
                unavailable
            }
        }
        .padding(NTheme.Space.m)
        .background { surface }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Inteligência artificial", "Artificial intelligence"))
        .accessibilityAction(.escape) { onClose() }
    }

    private var header: some View {
        HStack(spacing: NTheme.Space.s) {
            NocthlyFace(mood: mood, isActive: assist.stage == .writing)
                .foregroundStyle(NTheme.textPrimary)
                .frame(height: 16)
                .accessibilityHidden(true)
            Text(title).font(NTheme.Fonts.headline).foregroundStyle(NTheme.textPrimary).lineLimit(1).layoutPriority(1)
            if let scope {
                Text(scope).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            NIconButton("xmark", label: L("Fechar (Esc)", "Close (Esc)"), action: onClose)
                .keyboardShortcut(.cancelAction)
        }
        .frame(height: 20)
        .padding(.leading, NTheme.Space.xs)
    }

    private var mood: NocthlyFace.Mood {
        switch assist.stage {
        case .writing: .thinking
        case .failed: .error
        default: .neutral
        }
    }

    private var title: String {
        switch assist.stage {
        case .writing where assist.output.isEmpty: L("Pensando…", "Thinking…")
        case .writing: L("Escrevendo…", "Writing…")
        case .ready: assist.action?.title ?? ""
        case .failed: L("Não deu certo", "That did not work")
        case .unavailable: L("Nenhuma IA conectada", "No AI connected")
        case .asking, .closed: L("O que fazer?", "What should I do?")
        }
    }

    /// What the request is about, since the selection may be out of sight.
    private var scope: String? {
        switch assist.stage {
        case .asking, .ready:
            if assist.selection != nil { return L("no trecho selecionado", "on the selected text") }
            return assist.canUseText ? L("na nota inteira", "on the whole note") : nil
        default:
            return nil
        }
    }

    private var surface: some View {
        let shape = RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous)
        return ZStack {
            shape.fill(NTheme.surfaceRaised)
            shape.fill(RadialGradient(
                colors: [NTheme.accent.opacity(0.26), NTheme.accent.opacity(0.06), .clear], center: .topLeading,
                startRadius: 0, endRadius: 260
            ))
            shape.strokeBorder(NTheme.surfaceActive)
        }
    }

    private var shortWarning: some View {
        Label(
            L("Ficou bem menor que o original. Confira antes de substituir.", "Much shorter than the original. Check it before replacing."),
            systemImage: "exclamationmark.triangle.fill"
        )
        .font(NTheme.Fonts.caption)
        .foregroundStyle(NTheme.warning)
        .padding(.leading, NTheme.Space.xs)
    }

    private func problem(_ message: String, needsSettings: Bool) -> some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            explanation(message)
            HStack(spacing: NTheme.Space.s) {
                NButton(L("Tentar de novo", "Try again"), size: .small) { assist.retry() }
                NButton(L("Fazer outro pedido", "Ask something else"), kind: .ghost, size: .small) { assist.askAgain() }
                if needsSettings {
                    NButton(L("Abrir ajustes", "Open settings"), kind: .ghost, size: .small, action: onOpenSettings)
                }
            }
        }
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            explanation(L(
                "Entre em um agente que você já assina ou adicione uma chave para escrever com IA nas notas.",
                "Sign in to an agent you already pay for, or add a key, to write with AI in your notes."
            ))
            NButton(L("Configurar a IA", "Set up AI"), kind: .primary, size: .small, action: onOpenSettings)
        }
    }

    private func explanation(_ text: String) -> some View {
        Text(text)
            .font(NTheme.Fonts.body)
            .foregroundStyle(NTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, NTheme.Space.xs)
    }
}

/// A free request, or one of the usual ones. The arrows go through them and Return runs the one highlighted.
private struct AssistQuestion: View {
    @Bindable var assist: NoteAssist
    let onAskAssistant: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NTextField(placeholder, text: $assist.request, autofocus: true) { assist.submit() }
                .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                    assist.moveHighlight(by: press.key == .upArrow ? -1 : 1)
                    return .handled
                }
            if assist.canUseText {
                ChipFlow(spacing: 6) {
                    ForEach(Array(NoteAIAction.all.enumerated()), id: \.offset) { index, action in
                        NButton(action.title, symbol: action.symbol, size: .small) { assist.run(action) }
                            .overlay {
                                if assist.highlighted == index { Capsule().strokeBorder(NTheme.accent, lineWidth: 2) }
                            }
                            .accessibilityAddTraits(assist.highlighted == index ? .isSelected : [])
                    }
                    NButton(
                        L("Perguntar sobre a nota", "Ask about this note"), symbol: "bubble.left", kind: .ghost, size: .small,
                        action: onAskAssistant
                    )
                }
            }
        }
    }

    private var placeholder: String {
        assist.canUseText
            ? L("Peça uma mudança ou um texto novo", "Ask for a change or for new text")
            : L("Peça um texto novo", "Ask for new text")
    }
}

/// The result as it will look, in a box that grows with it up to a limit.
private struct AssistPreview: View {
    private static let maximumHeight: CGFloat = 168

    let text: String
    let isWriting: Bool
    @State private var contentHeight: CGFloat = 0
    @State private var position = ScrollPosition(edge: .top)

    var body: some View {
        if text.isEmpty {
            // Two lines that are not there yet, so that the box does not jump when they arrive.
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                Capsule().fill(NTheme.surface).frame(maxWidth: 300).frame(height: 8)
                Capsule().fill(NTheme.surface).frame(maxWidth: 220).frame(height: 8)
            }
            .padding(.vertical, 6)
            .padding(.leading, NTheme.Space.xs)
            .accessibilityHidden(true)
        } else {
            NScroll(position: $position) {
                MarkdownView(text, isStreaming: isWriting)
                    .padding(.horizontal, NTheme.Space.xs)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .frame(height: min(max(contentHeight, 20), Self.maximumHeight))
            .onChange(of: text) {
                // Follows the text, unless the person went back to read.
                if isWriting, !position.isPositionedByUser { position.scrollTo(edge: .bottom) }
            }
        }
    }
}

/// Accept, try again or throw away.
private struct AssistAnswer: View {
    let assist: NoteAssist
    let result: NoteAIResult
    let onDiscard: @MainActor () -> Void

    var body: some View {
        let suggested = assist.suggestedPlacement
        HStack(spacing: NTheme.Space.s) {
            NButton(title(suggested), kind: .primary, size: .small) { assist.accept(suggested) }
                .keyboardShortcut(.return)
                .nTooltip("⌘↩")
            if suggested == .replace {
                NButton(title(.insert), size: .small) { assist.accept(.insert) }
            } else if assist.canReplace {
                NButton(title(.replace), size: .small) { assist.accept(.replace) }
            }
            NIconButton("arrow.clockwise", label: L("Escrever de novo", "Write it again")) { assist.retry() }
            Spacer(minLength: 0)
            NButton(L("Descartar", "Discard"), kind: .ghost, size: .small, action: onDiscard)
        }
    }

    private func title(_ placement: NoteAIPlacement) -> String {
        switch placement {
        case .replace: L("Substituir", "Replace")
        case .insert: result.action == .proceed || result.note.isEmpty ? L("Adicionar", "Add") : L("Inserir abaixo", "Insert below")
        }
    }
}

/// Puts buttons side by side and breaks the line when they do not fit.
nonisolated struct ChipFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let frames = Self.frames(for: sizes, width: proposal.width ?? .infinity, spacing: spacing)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        for (subview, frame) in zip(subviews, Self.frames(for: sizes, width: bounds.width, spacing: spacing)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading, proposal: ProposedViewSize(frame.size)
            )
        }
    }

    static func frames(for sizes: [CGSize], width: CGFloat, spacing: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0
        for size in sizes {
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            // One wider than the line is cut to it.
            let size = CGSize(width: min(size.width, width), height: size.height)
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return frames
    }
}
