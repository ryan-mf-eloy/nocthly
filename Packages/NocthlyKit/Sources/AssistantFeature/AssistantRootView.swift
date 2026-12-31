import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Conversations with the assistant, one at a time. The past ones are a page of the same screen.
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
    private let opensPicker: Bool

    private enum Page: Hashable { case conversation, history }

    /// - Parameter session: the one the app keeps. Without it, answers stop being followed when the view goes away.
    public init(services: AppServices, notch: NotchModel, settings: SettingsStore, session: AssistantSession? = nil) {
        self.init(
            services: services, notch: notch,
            session: session ?? AssistantSession(services: services, notch: notch, settings: settings),
            history: HistoryModel(services: services)
        )
    }

    init(
        services: AppServices, notch: NotchModel, session: AssistantSession, history: HistoryModel, isHistoryOpen: Bool = false,
        opensPicker: Bool = false
    ) {
        self.services = services
        self.notch = notch
        self.opensPicker = opensPicker
        _session = State(initialValue: session)
        _history = State(initialValue: history)
        _attacher = State(initialValue: ImageAttacher(services: services))
        _isHistoryOpen = State(initialValue: isHistoryOpen)
        _conversation = State(initialValue: Self.conversation(in: notch.state.route) ?? nil)
    }

    public var body: some View {
        let thread = session.thread(for: shown)
        NPages(isHistoryOpen ? Page.history : .conversation, depth: isHistoryOpen ? 1 : 0) { page in
            switch page {
            case .conversation: conversation(thread)
            case .history: past
            }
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

    // MARK: Pages

    private func conversation(_ thread: AssistantThread) -> some View {
        NScreen(notch, title: thread.title.isEmpty ? L("Nova conversa", "New conversation") : thread.title) {
            // A conversation that began keeps its own project, named beside where one writes. The one in use can be another,
            // and only says where the next conversation begins.
            if shown == nil { NProjectSwitcher(services.projectDesk, notch: notch) }
            let menu = menu(of: thread)
            if !menu.isEmpty { NMenu(icon: "ellipsis", label: L("Mais ações", "More actions"), items: menu) }
            if shown != nil { NIconButton("plus", label: L("Nova conversa", "New conversation"), action: startNew) }
        } accessory: {
            NIconButton("sidebar.left", label: L("Conversas", "Conversations")) { isHistoryOpen = true }
                .overlay(alignment: .topTrailing) {
                    if !session.unread.isEmpty {
                        Circle().fill(NTheme.accent).frame(width: 6, height: 6).offset(x: -3, y: 4).accessibilityHidden(true)
                    }
                }
                .accessibilityValue(session.unread.isEmpty ? "" : L("há respostas novas", "there are new answers"))
        } content: {
            ConversationView(
                thread: thread, session: session, attacher: attacher, opensPicker: opensPicker, onNew: startNew, onFailure: report
            )
            .id(thread.id)
            .transition(.opacity)
        }
        .nAnimation(.control, value: thread.title)
        .nAnimation(.route, value: thread.id)
    }

    /// What is not worth a button of its own.
    private func menu(of thread: AssistantThread) -> [NMenuItem] {
        let desk = services.projectDesk
        guard desk.hasProjects else { return [NProject.newItem(notch)] }
        guard thread.phase == .ready, !thread.isEmpty else { return [] }
        return NProject.menu(desk, selected: thread.projectID, none: L("Tudo", "Everything")) { project in
            Task { do { try await thread.move(to: project) } catch { report(error) } }
        }
    }

    private var past: some View {
        // The header has no room for the name of the page and of a project, and the list says what it is.
        let title = services.projectDesk.hasProjects ? nil : L("Conversas", "Conversations")
        return NScreen(notch, title: title, back: NBack(L("Voltar", "Back")) { isHistoryOpen = false }) {
            NSearchField(
                L("Buscar conversas", "Search conversations"), text: $history.query, collapses: true, autofocus: true,
                onMove: { history.moveSelection(by: $0) }, onSubmit: { if let id = history.selection { open(id) } }
            )
        } accessory: {
            NProjectSwitcher(services.projectDesk, notch: notch)
        } content: {
            HistoryView(
                model: history, session: session, onClose: { isHistoryOpen = false }, onNew: startNew, onOpen: open, onDelete: delete,
                onMove: move, onFailure: report
            )
        }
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

    /// A new one is there to be written in at once.
    private func startNew() {
        isHistoryOpen = false
        session.startNew()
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

    private func move(_ conversation: Conversation, to project: UUID?) {
        guard conversation.projectID != project else { return }
        Task {
            do {
                let undo = try await history.move(conversation, to: project)
                let name = services.projectDesk.project(project)?.name
                let message = name.map { L("Agora em \($0)", "Now in \($0)") } ?? L("Fora do projeto", "Out of the project")
                toast = NToastItem(message, symbol: "checkmark") {
                    Task { do { try await undo() } catch { report(error) } }
                }
            } catch { report(error) }
        }
    }

    private func report(_ error: any Error) {
        toast = NToastItem(error.localizedDescription, symbol: "exclamationmark.triangle")
    }
}
