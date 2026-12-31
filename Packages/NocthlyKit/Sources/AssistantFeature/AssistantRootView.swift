import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Conversations with the assistant. Made for 640 × 460 points, including the strip beside the camera housing.
public struct AssistantRootView: View {
    private let services: AppServices
    private let notch: NotchModel
    @State private var session: AssistantSession
    @State private var history: HistoryModel
    @State private var attacher: ImageAttacher
    @State private var isHistoryOpen: Bool
    /// The last conversation shown, so nothing changes while the panel moves to another screen.
    @State private var conversation: UUID?
    @State private var toast: NToastItem?

    /// - Parameter session: the one the app keeps. Without it, answers stop being followed when the view goes away.
    public init(services: AppServices, notch: NotchModel, settings: SettingsStore, session: AssistantSession? = nil) {
        self.init(
            services: services, notch: notch,
            session: session ?? AssistantSession(services: services, notch: notch, settings: settings),
            history: HistoryModel(repository: services.conversations)
        )
    }

    init(services: AppServices, notch: NotchModel, session: AssistantSession, history: HistoryModel, isHistoryOpen: Bool = false) {
        self.services = services
        self.notch = notch
        _session = State(initialValue: session)
        _history = State(initialValue: history)
        _attacher = State(initialValue: ImageAttacher(services: services))
        _isHistoryOpen = State(initialValue: isHistoryOpen)
        _conversation = State(initialValue: Self.conversation(in: notch.state.route) ?? nil)
    }

    public var body: some View {
        let thread = session.thread(for: shown)
        VStack(spacing: 0) {
            header(thread)
            ZStack {
                if isHistoryOpen {
                    HistoryView(
                        model: history, session: session, onClose: { isHistoryOpen = false }, onOpen: open, onDelete: delete, onFailure: report
                    )
                        .transition(.opacity)
                } else {
                    ConversationView(thread: thread, session: session, attacher: attacher, onNew: startNew, onToast: { toast = $0 })
                        .id(thread.id)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .nAnimation(.route, value: isHistoryOpen)
        }
        .background { shortcuts(thread) }
        .nToast($toast)
        .task {
            session.start()
            await session.models.load()
        }
        .onChange(of: services.handoff.draft, initial: true) { takeDraft() }
        .onChange(of: Screen(isExpanded: notch.state.isExpanded, route: notch.state.route), initial: true) { _, screen in
            follow(screen)
        }
        .onDisappear { session.hide() }
    }

    // MARK: Header

    private func header(_ thread: AssistantThread) -> some View {
        NPanelHeader(notch) {
            NIconButton(
                isHistoryOpen ? "chevron.left" : "clock.arrow.circlepath",
                label: isHistoryOpen ? L("Voltar à conversa", "Back to the conversation") : L("Conversas", "Conversations")
            ) { isHistoryOpen.toggle() }
            .overlay(alignment: .topTrailing) {
                if !isHistoryOpen, !session.unread.isEmpty {
                    Circle().fill(NTheme.accent).frame(width: 7, height: 7).offset(x: -3, y: 3).accessibilityHidden(true)
                }
            }
            .nTooltip(isHistoryOpen ? L("Voltar", "Back") : L("Conversas ⌘F", "Conversations ⌘F"))
            Text(title(thread))
                .font(NTheme.Fonts.headline)
                .foregroundStyle(NTheme.textPrimary)
                .lineLimit(1)
                .contentTransition(.opacity)
                .nAnimation(.control, value: thread.title)
                .accessibilityAddTraits(.isHeader)
        } trailing: {
            if isHistoryOpen || shown != nil {
                NIconButton("square.and.pencil", label: L("Nova conversa", "New conversation"), action: startNew)
                    .nTooltip(L("Nova conversa ⌘N", "New conversation ⌘N"))
            }
        }
        .padding(.horizontal, NTheme.Space.l)
    }

    private func title(_ thread: AssistantThread) -> String {
        if isHistoryOpen { return L("Conversas", "Conversations") }
        if !thread.title.isEmpty { return thread.title }
        return thread.isEmpty ? L("Assistente", "Assistant") : L("Nova conversa", "New conversation")
    }

    // MARK: Keyboard

    /// Shortcuts that work wherever the focus is.
    private func shortcuts(_ thread: AssistantThread) -> some View {
        Group {
            Button("") { startNew() }.keyboardShortcut("n", modifiers: .command)
            Button("") { isHistoryOpen.toggle() }.keyboardShortcut("f", modifiers: .command)
            Button("") { thread.stop() }.keyboardShortcut(".", modifiers: .command).disabled(!thread.isRunning)
            Button("") { thread.beginEditing() }.keyboardShortcut("e", modifiers: .command).disabled(!thread.canEdit || isHistoryOpen)
        }
        .buttonStyle(.plain)
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    // MARK: Navigation

    private struct Screen: Equatable {
        var isExpanded: Bool
        var route: NotchRoute
    }

    private static func conversation(in route: NotchRoute) -> UUID?? {
        if case .assistant(let conversation) = route { .some(conversation) } else { nil }
    }

    /// The route's conversation, read directly so a new conversation keeps its views when it gets its own route.
    private var shown: UUID? {
        if let current = Self.conversation(in: notch.state.route) { current } else { conversation }
    }

    private func follow(_ screen: Screen) {
        guard screen.isExpanded, let current = Self.conversation(in: screen.route) else { return session.hide() }
        if conversation != current {
            conversation = current
            isHistoryOpen = false
        }
        session.show(current)
    }

    private func takeDraft() {
        guard let draft = services.handoff.take() else { return }
        isHistoryOpen = false
        session.accept(draft)
    }

    private func startNew() {
        isHistoryOpen = false
        if shown != nil { notch.send(.open(.assistant(conversation: nil))) }
    }

    private func open(_ conversation: UUID) {
        isHistoryOpen = false
        notch.send(.open(.assistant(conversation: conversation)))
    }

    private func delete(_ deleted: Conversation) {
        Task {
            do {
                session.forget(deleted.id)
                let undo = try await history.delete(deleted)
                if shown == deleted.id {
                    // Set first, or following the route would close the list the person is in.
                    conversation = nil
                    notch.send(.open(.assistant(conversation: nil)))
                }
                toast = NToastItem(L("Conversa apagada", "Conversation deleted")) {
                    Task { do { try await undo() } catch { report(error) } }
                }
            } catch { report(error) }
        }
    }

    private func report(_ error: any Error) {
        toast = NToastItem(error.localizedDescription, symbol: "exclamationmark.triangle")
    }
}
