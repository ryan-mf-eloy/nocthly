import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The conversation so far. It follows new text only while the end is in view.
struct TranscriptView: View {
    let thread: AssistantThread
    let session: AssistantSession
    let onFailure: @MainActor (any Error) -> Void
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var follow = ScrollFollow()
    @State private var shownTurns = TranscriptView.pageSize
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    /// Long conversations open fast because only the end is drawn.
    private static let pageSize = 12

    var body: some View {
        ScrollViewReader { scroller in
            transcript.environment(\.widgetReveal, { id in
                withAnimation(NMotion.route.animation(reduced: reduceMotion)) { scroller.scrollTo(id) }
            })
        }
    }

    @ViewBuilder private var transcript: some View {
        let turns = thread.turns.suffix(shownTurns)
        NScroll(position: $position) {
            VStack(alignment: .leading, spacing: NTheme.Space.xl) {
                if thread.turns.count > turns.count { earlier }
                ForEach(turns) { turn in
                    TurnView(turn: turn, isLast: turn.id == thread.turns.last?.id, thread: thread, session: session, onFailure: onFailure)
                }
            }
            .padding(.horizontal, NTheme.Space.inset)
            .padding(.vertical, NTheme.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .nAnimation(.route, value: thread.widgets?.layout)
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
    let onFailure: @MainActor (any Error) -> Void
    @State private var isHovered = false

    var body: some View {
        let isLive = isLast && thread.isRunning, sections = turn.sections
        let next = isLast && !isLive && thread.outcome == nil ? NextStep(answer: turn.answer) : nil
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            if turn.canAskAgain { QuestionBubble(turn: turn, attachments: session.services.attachments, onOpen: open, onFollow: session.open, onEdit: isLast && thread.canEdit ? edit : nil) }
            ForEach(sections) { section in
                SectionView(section: section, isLive: isLive && section.id == sections.last?.id, services: session.services)
                    .transition(.opacity)
            }
            if isLive, sections.isEmpty { ThinkingLine(label: thread.progress).transition(.opacity) }
            if isLast, let outcome = thread.outcome { OutcomeView(outcome: outcome, thread: thread, session: session) }
            if !isLive { actions(next) }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .nAnimation(.route, value: sections.count)
        .nAnimation(.route, value: isLive)
    }

    private func open(_ file: FileAttachment) {
        Task { do { try await session.open(file) } catch { onFailure(error) } }
    }

    private func edit() {
        thread.beginEditing()
        session.notch.write(in: .assistant(conversation: thread.id))
    }

    private func actions(_ next: NextStep?) -> some View {
        HStack(spacing: 2) {
            if let next {
                NButton(next.title, kind: .secondary) { thread.ask(next.question) }
                    .padding(.trailing, 6)
                    .transition(.opacity.combined(with: .offset(y: 6)))
            }
            HStack(spacing: 2) {
                if !turn.answer.isEmpty {
                    CopyButton { session.services.system.copyToClipboard(turn.answer) }
                }
                if isLast, turn.canAskAgain {
                    if needsRetry {
                        NButton(L("Tentar de novo", "Try again"), symbol: "arrow.clockwise", size: .small) { thread.retry() }
                    } else {
                        NIconButton("arrow.clockwise", label: L("Responder de novo", "Answer again")) { thread.retry() }
                    }
                }
                if isHovered, let model = turn.model {
                    Text(session.models.name(of: model)).nText(.caption, NTheme.textTertiary).lineLimit(1)
                        .padding(.leading, NTheme.Space.xs)
                        .transition(.opacity)
                }
            }
            .opacity(isLast || isHovered ? 1 : 0)
        }
        // The icons line up with the text above them.
        .padding(.leading, next != nil || (needsRetry && turn.answer.isEmpty) ? 0 : -7)
        .animation(NMotion.hover, value: isHovered)
    }

    /// There is no answer to do again, but one to get.
    private var needsRetry: Bool {
        guard isLast else { return false }
        return switch thread.outcome {
        case .failed, .unanswered: true
        case .stopped, .cut, nil: false
        }
    }
}

/// Says that it copied where it was clicked.
private struct CopyButton: View {
    let action: @MainActor () -> Void
    @State private var copies = 0
    @State private var isCopied = false

    var body: some View {
        NIconButton(isCopied ? "checkmark" : "doc.on.doc", label: isCopied ? L("Copiado", "Copied") : L("Copiar", "Copy")) {
            action()
            copies += 1
        }
        .task(id: copies) {
            guard copies > 0 else { return }
            isCopied = true
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { isCopied = false }
        }
    }
}

private struct SectionView: View {
    let section: Turn.Section
    /// More of it may still come.
    let isLive: Bool
    let services: AppServices

    private var system: any SystemActions { services.system }

    var body: some View {
        switch section.content {
        case .work(let work): WorkView(work: work, isLive: isLive, onOpen: system.open, memories: services.memories)
        case .answer(let text): MarkdownView(text, isStreaming: isLive, onCopy: system.copyToClipboard, onOpen: system.open)
        }
    }
}

private struct QuestionBubble: View {
    let turn: Turn
    let attachments: (any AttachmentsRepository)?
    let onOpen: @MainActor (FileAttachment) -> Void
    let onFollow: @MainActor (MessageReference) -> Void
    /// `nil` when this question cannot be asked in another way.
    let onEdit: (@MainActor () -> Void)?
    @State private var isExpanded = false
    @State private var isHovered = false

    private static let shortLines = 8

    var body: some View {
        VStack(alignment: .trailing, spacing: NTheme.Space.s) {
            let pictures = turn.files.filter { $0.kind == .image }, others = turn.files.filter { $0.kind != .image }
            if !turn.images.isEmpty || !pictures.isEmpty {
                Wrap(spacing: NTheme.Space.s, isTrailing: true) {
                    ForEach(turn.images) { ImageThumbnail($0, side: 64) }
                    ForEach(pictures) { file in ImageThumbnail(file, in: attachments, side: 64, onOpen: { onOpen(file) }) }
                }
            }
            if !others.isEmpty {
                Wrap(spacing: NTheme.Space.s, isTrailing: true) {
                    ForEach(others) { file in NFileChip(file.name, kind: file.kind, detail: file.measure, onOpen: { onOpen(file) }) }
                }
            }
            if !turn.question.isEmpty { bubble }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .onHover { isHovered = $0 }
    }

    private var bubble: some View {
        HStack(spacing: NTheme.Space.xs) {
            if let onEdit {
                NIconButton("pencil", label: L("Editar a pergunta", "Edit the question"), action: onEdit)
                    .opacity(isHovered ? 1 : 0)
                    .animation(NMotion.hover, value: isHovered)
            }
            words
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(NTheme.surface, in: RoundedRectangle(cornerRadius: NTheme.Radius.popover, style: .continuous))
                .onTapGesture { isExpanded.toggle() }
                .accessibilityLabel(L("Você: ", "You: ") + turn.question)
        }
        .frame(maxWidth: 440, alignment: .trailing)
    }

    @ViewBuilder private var words: some View {
        if turn.references.isEmpty {
            Text(turn.question)
                .nText(.body, NTheme.textPrimary)
                .lineSpacing(2)
                .lineLimit(isExpanded ? nil : Self.shortLines)
        } else {
            MentionedText(turn.question, turn.references, lines: isExpanded ? nil : Self.shortLines, onOpen: onFollow)
        }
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
            line(L("Sem resposta", "No answer"))
        case .cut:
            line(L("A resposta chegou ao limite de tamanho", "The answer reached its length limit")) {
                NButton(L("Continuar", "Continue"), size: .small) {
                    thread.ask(L("Continue de onde parou.", "Continue where you stopped."))
                }
            }
        case .failed(let message, let needsSettings):
            HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.s) {
                Image(systemName: "exclamationmark.triangle").font(NTheme.Fonts.symbol(12)).foregroundStyle(NTheme.warning)
                    .accessibilityHidden(true)
                Text(message).nText(.body, NTheme.textPrimary).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                if needsSettings {
                    NButton(L("Conectar", "Connect"), kind: .primary, size: .small) { session.notch.send(.open(.settings(.ai))) }
                        .padding(.leading, NTheme.Space.xs)
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    private func line(_ text: String, @ViewBuilder action: () -> some View = { EmptyView() }) -> some View {
        HStack(spacing: NTheme.Space.s) {
            Text(text).nText(.caption, NTheme.textSecondary)
            action()
        }
    }
}
