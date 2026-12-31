import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The conversation so far. It follows new text only while the end is in view.
struct TranscriptView: View {
    let thread: AssistantThread
    let session: AssistantSession
    let onToast: @MainActor (NToastItem) -> Void
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var follow = ScrollFollow()
    @State private var shownTurns = TranscriptView.pageSize
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    /// Long conversations open fast because only the end is drawn.
    private static let pageSize = 12

    var body: some View {
        let turns = thread.turns.suffix(shownTurns)
        NScroll(position: $position) {
            VStack(alignment: .leading, spacing: NTheme.Space.xl) {
                if thread.turns.count > turns.count { earlier }
                ForEach(turns) { turn in
                    TurnView(turn: turn, isLast: turn.id == thread.turns.last?.id, thread: thread, session: session, onToast: onToast)
                }
            }
            .padding(.horizontal, NTheme.Space.xxl)
            .padding(.vertical, NTheme.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .onScrollGeometryChange(for: ScrollFollow.Position.self) { geometry in
            ScrollFollow.Position(
                offset: geometry.contentOffset.y, content: geometry.contentSize.height, container: geometry.containerSize.height
            )
        } action: { _, new in
            switch follow.update(new) {
            case .end: position.scrollTo(edge: .bottom)
            case .offset(let offset): position.scrollTo(y: offset)
            case nil: break
            }
        }
        .onChange(of: thread.turns.last?.id) {
            follow.jump()
            withAnimation(NMotion.route.animation(reduced: reduceMotion)) { position.scrollTo(edge: .bottom) }
        }
        .overlay(alignment: .bottom) {
            if !follow.isFollowing {
                NIconButton("arrow.down", label: L("Ir para o fim", "Go to the end"), kind: .surface) {
                    follow.jump()
                    withAnimation(NMotion.route.animation(reduced: reduceMotion)) { position.scrollTo(edge: .bottom) }
                }
                .background(NTheme.surfaceRaised, in: Circle())
                .padding(.bottom, NTheme.Space.xs)
                .transition(.scale(scale: 0.7).combined(with: .opacity))
            }
        }
        .nAnimation(.control, value: follow.isFollowing)
    }

    private var earlier: some View {
        NButton(L("Mostrar anteriores", "Show earlier"), kind: .ghost, size: .small) {
            follow.reveal()
            shownTurns += Self.pageSize
        }
        .frame(maxWidth: .infinity)
    }
}

private struct TurnView: View {
    let turn: Turn
    let isLast: Bool
    let thread: AssistantThread
    let session: AssistantSession
    let onToast: @MainActor (NToastItem) -> Void
    @State private var isHovered = false

    var body: some View {
        let isLive = isLast && thread.isRunning
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            if turn.canAskAgain { QuestionBubble(turn: turn) }
            ForEach(turn.blocks) { block in
                BlockView(block: block, isLive: isLive && block.id == turn.blocks.last?.id, system: session.services.system)
                    .transition(.opacity)
            }
            if isLive, !isWriting { ThinkingLine() }
            if isLast, let outcome = thread.outcome { OutcomeView(outcome: outcome, thread: thread, session: session) }
            if !isLive { actions }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .nAnimation(.route, value: turn.blocks.count)
    }

    /// The last block says by itself that work goes on.
    private var isWriting: Bool {
        switch turn.blocks.last?.content {
        case .answer, .reasoning: true
        case .tools(let tools): tools.contains(where: \.isActive)
        case nil: false
        }
    }

    private var actions: some View {
        HStack(spacing: 2) {
            if !turn.answer.isEmpty {
                NIconButton("doc.on.doc", label: L("Copiar resposta", "Copy answer")) {
                    session.services.system.copyToClipboard(turn.answer)
                    onToast(NToastItem(L("Resposta copiada", "Answer copied"), symbol: "checkmark", duration: 2))
                }
                .nTooltip(L("Copiar", "Copy"))
            }
            if isLast, turn.canAskAgain {
                NIconButton("arrow.clockwise", label: L("Responder de novo", "Answer again")) { thread.retry() }
                    .nTooltip(L("Responder de novo", "Answer again"))
                NIconButton("pencil", label: L("Editar a pergunta", "Edit the question")) { thread.beginEditing() }
                    .nTooltip(L("Editar a pergunta ⌘E", "Edit the question ⌘E"))
            }
            if let model = turn.model {
                Text(session.models.name(of: model))
                    .font(NTheme.Fonts.caption)
                    .foregroundStyle(NTheme.textTertiary)
                    .lineLimit(1)
                    .padding(.leading, NTheme.Space.xs)
            }
        }
        // The icons line up with the text above them.
        .padding(.leading, -7)
        .padding(.top, -NTheme.Space.xs)
        .opacity(isLast || isHovered ? 1 : 0)
        .animation(NMotion.hover, value: isHovered)
    }
}

private struct QuestionBubble: View {
    let turn: Turn
    @State private var isExpanded = false

    private static let shortLines = 8

    var body: some View {
        VStack(alignment: .trailing, spacing: NTheme.Space.s) {
            if !turn.images.isEmpty {
                HStack(spacing: NTheme.Space.s) {
                    ForEach(turn.images.prefix(4)) { ImageThumbnail(image: $0, side: 72) }
                    if turn.images.count > 4 {
                        Text("+\(turn.images.count - 4)").font(NTheme.Fonts.label).foregroundStyle(NTheme.textSecondary)
                    }
                }
            }
            if !turn.question.isEmpty {
                Text(turn.question)
                    .font(NTheme.Fonts.body)
                    .foregroundStyle(NTheme.textPrimary)
                    .lineLimit(isExpanded ? nil : Self.shortLines)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(NTheme.surfaceActive, in: RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous))
                    .onTapGesture { isExpanded.toggle() }
                    .accessibilityLabel(L("Você: ", "You: ") + turn.question)
            }
        }
        .frame(maxWidth: 440, alignment: .trailing)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct BlockView: View {
    let block: Turn.Block
    /// More of this block may still come.
    let isLive: Bool
    let system: any SystemActions

    var body: some View {
        switch block.content {
        case .reasoning(let text):
            ReasoningView(text: text, isLive: isLive)
        case .tools(let tools):
            ToolList(tools: tools, onOpen: system.open)
        case .answer(let text):
            MarkdownView(text, isStreaming: isLive, onCopy: system.copyToClipboard, onOpen: system.open)
        }
    }
}

/// The model's reasoning: one line, the whole of it on request.
private struct ReasoningView: View {
    let text: String
    let isLive: Bool
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            Button { isExpanded.toggle() } label: {
                HStack(spacing: NTheme.Space.s) {
                    if isLive {
                        NocthlyFace(mood: .thinking).foregroundStyle(NTheme.textSecondary).frame(height: 14)
                    }
                    Text(isLive ? lastLine : L("Raciocínio", "Reasoning")).lineLimit(1).truncationMode(.head)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .font(NTheme.Fonts.caption)
                .foregroundStyle(NTheme.textSecondary)
                .frame(minHeight: 22)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isLive ? L("Pensando", "Thinking") : L("Raciocínio", "Reasoning"))
            .accessibilityHint(isExpanded ? L("Recolhe o texto", "Hides the text") : L("Mostra o texto", "Shows the text"))
            if isExpanded {
                Text(text)
                    .font(NTheme.Fonts.caption)
                    .foregroundStyle(NTheme.textSecondary)
                    .lineSpacing(2)
                    .padding(.leading, NTheme.Space.m)
                    .overlay(alignment: .leading) { Capsule().fill(NTheme.line).frame(width: 2) }
                    .transition(.opacity)
            }
        }
        .nAnimation(.control, value: isExpanded)
    }

    private var lastLine: String {
        let line = text.split(whereSeparator: \.isNewline).last.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " *#")) }
        return line.flatMap { $0.isEmpty ? nil : $0 } ?? L("Pensando", "Thinking")
    }
}

private struct ThinkingLine: View {
    var body: some View {
        HStack(spacing: NTheme.Space.s) {
            NocthlyFace(mood: .thinking).foregroundStyle(NTheme.textPrimary).frame(height: 16)
            Text(L("Pensando", "Thinking")).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
        }
        .frame(minHeight: 22)
        .transition(.opacity)
        .accessibilityElement(children: .combine)
    }
}

/// Why there is no complete answer, and what to do about it.
private struct OutcomeView: View {
    let outcome: TurnOutcome
    let thread: AssistantThread
    let session: AssistantSession

    var body: some View {
        switch outcome {
        case .stopped:
            line(L("Interrompida", "Stopped"))
        case .unanswered:
            line(L("Sem resposta", "No answer")) {
                NButton(L("Perguntar de novo", "Ask again"), kind: .ghost, size: .small) { thread.retry() }
            }
        case .cut:
            line(L("A resposta chegou ao tamanho máximo", "The answer reached its longest size")) {
                NButton(L("Continuar", "Continue"), size: .small) {
                    thread.ask(L("Continue de onde parou.", "Continue where you stopped."))
                }
            }
        case .failed(let message, let needsSettings):
            failure(message, needsSettings: needsSettings)
        }
    }

    private func line(_ text: String, @ViewBuilder action: () -> some View = { EmptyView() }) -> some View {
        HStack(spacing: NTheme.Space.s) {
            Text(text).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
            action()
        }
    }

    private func failure(_ message: String, needsSettings: Bool) -> some View {
        HStack(alignment: .center, spacing: NTheme.Space.m) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(NTheme.warning).accessibilityHidden(true)
            Text(message)
                .font(NTheme.Fonts.body)
                .foregroundStyle(NTheme.textPrimary)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: NTheme.Space.xs) {
                NButton(L("Tentar de novo", "Try again"), kind: needsSettings ? .ghost : .secondary, size: .small) { thread.retry() }
                if needsSettings {
                    NButton(L("Abrir Ajustes", "Open Settings"), size: .small) { session.notch.send(.open(.settings(.ai))) }
                }
            }
            .fixedSize()
        }
        .padding(NTheme.Space.m)
        .background(NTheme.warning.opacity(0.1), in: RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}
