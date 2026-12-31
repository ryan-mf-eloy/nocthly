import Foundation
import NocthlyCore
import NocthlyDesign
import Observation

/// The connections, the page being shown and everything that can be done with them.
@Observable
final class ConnectionsModel {
    enum Page: Hashable {
        case list
        /// A service of the catalogue being added, or changed when it has a connection.
        case setup(service: String, connection: UUID?)
        case custom(connection: UUID?)
        case importing
        /// Commands that will run on this Mac, waiting for a yes.
        case review
        case detail(UUID)
        case allowed
    }

    let services: AppServices
    let notch: NotchModel
    let settings: SettingsStore
    let catalog: [CatalogEntry]

    /// `nil` until the first answer.
    private(set) var states: [ConnectionState]?
    private(set) var page = Page.list
    private(set) var isMovingBack = false
    var toast: NToastItem?

    /// What the current page is filling in. They live here so that going to the review and back loses nothing.
    var setup: SetupModel?
    var custom = CustomServerForm()
    var customFailure: String?
    var importText = ""
    var importReview: ImportReview?
    var importFailure: String?
    private(set) var commands: [NewConnection] = []
    private(set) var isSaving = false

    /// What cannot be taken back waits for a yes.
    enum Question { case signOut, remove }
    private(set) var question = Question.remove
    var isAsking = false

    /// Groups the tools were first seen in, by connection.
    @ObservationIgnored private var knownAccess: [UUID: [String: ToolAccess]] = [:]
    /// Changes on their way to the disk. They win over what the stream says until they get there.
    @ObservationIgnored private var unsaved: [UUID: (config: ConnectionConfig, count: Int)] = [:]
    @ObservationIgnored private var saving: Task<Void, Never>?
    /// Where the review came from.
    @ObservationIgnored private var reviewOrigin = Page.list

    init(services: AppServices, notch: NotchModel, settings: SettingsStore) {
        self.services = services
        self.notch = notch
        self.settings = settings
        catalog = services.connections.catalog()
    }

    // MARK: Following

    /// Runs while the screen is visible.
    func watch() async {
        for await states in services.connections.states() { apply(states) }
    }

    func apply(_ new: [ConnectionState]) {
        states = new.map { state in
            guard let pending = unsaved[state.id] else { return state }
            var state = state
            state.config = pending.config
            return state
        }
        for state in new {
            for tool in state.tools {
                let key = ToolPolicies.key(tool)
                if knownAccess[state.id]?[key] == nil {
                    knownAccess[state.id, default: [:]][key] = ToolPolicies.access(of: tool, in: state.config)
                }
            }
        }
        if case .detail(let id) = page, state(id) == nil { go(to: .list, back: true) }
        setup?.follow(state(setup?.connectionID))
    }

    func state(_ id: UUID?) -> ConnectionState? { states?.first { $0.id == id } }

    func entry(_ id: String?) -> CatalogEntry? { catalog.first { $0.id == id } }

    /// The service of a connection, only when it really goes to the address in the catalogue.
    func service(of config: ConnectionConfig) -> CatalogEntry? {
        entry(config.catalogID).flatMap { $0.transport == config.transport ? $0 : nil }
    }

    /// Services that are not connected yet, in the order of the catalogue.
    var offered: [CatalogEntry] {
        let used = Set((states ?? []).compactMap(\.config.catalogID))
        return catalog.filter { !used.contains($0.id) }
    }

    // MARK: Navigation

    func go(to page: Page, back: Bool = false) {
        guard page != self.page else { return }
        isMovingBack = back
        self.page = page
    }

    /// One step up. `false` at the list, where Esc closes the panel.
    @discardableResult
    func goBack() -> Bool {
        switch page {
        case .list:
            return false
        case .review:
            go(to: reviewOrigin, back: true)
        case .importing where importReview != nil:
            importReview = nil
        case .setup(_, nil):
            // One that failed and was left behind would only be in the way. A login still open in the browser goes on.
            if case .failed = setup?.phase { setup?.cancel() }
            leaveForms(for: .list)
        case .setup(_, let id?), .custom(let id?):
            leaveForms(for: .detail(id))
        default:
            leaveForms(for: .list)
        }
        return true
    }

    private func leaveForms(for page: Page) {
        setup?.onDone = nil
        go(to: page, back: true)
    }

    /// Called when a page is off the screen, so that it does not empty itself while it fades. Nothing typed stays
    /// in memory after that: some of it are keys.
    func pageLeft() {
        switch page {
        case .list, .detail, .allowed: forgetForms()
        case .setup, .custom, .importing, .review: break
        }
    }

    private func forgetForms() {
        setup?.onDone = nil
        setup = nil
        custom = CustomServerForm()
        customFailure = nil
        importText = ""
        importReview = nil
        importFailure = nil
        commands = []
    }

    func open(_ entry: CatalogEntry) {
        forgetForms()
        let names = Set((states ?? []).map(\.config.name))
        begin(SetupForm(entry: entry, takenNames: names))
        go(to: .setup(service: entry.id, connection: nil))
        // One click is one click.
        if entry.signIn == .oneClick { setup?.submit() }
    }

    private func begin(_ form: SetupForm) {
        let setup = SetupModel(form: form, connections: services.connections)
        setup.onDone = { [weak self] id in
            guard let self else { return }
            go(to: .detail(id))
            toast = NToastItem(L("\(form.entry.name) conectado", "\(form.entry.name) connected"), symbol: "checkmark")
        }
        self.setup = setup
    }

    func openCustom(_ kind: CustomServerForm.Kind = .web) {
        forgetForms()
        custom.kind = kind
        go(to: .custom(connection: nil))
    }

    func openImport() {
        forgetForms()
        go(to: .importing)
    }

    func edit(_ state: ConnectionState) {
        forgetForms()
        if let entry = service(of: state.config) {
            begin(SetupForm(entry: entry, existing: state.config))
            go(to: .setup(service: entry.id, connection: state.id))
        } else {
            custom = CustomServerForm(existing: state.config)
            go(to: .custom(connection: state.id))
        }
    }

    /// One-click services have nothing to fill in.
    func canEdit(_ config: ConnectionConfig) -> Bool { service(of: config).map { !$0.inputs.isEmpty } ?? true }

    // MARK: Adding

    func cancelSetup() {
        guard let setup else { return }
        setup.cancel()
        // Without fields there is nothing to go back to.
        if setup.form.entry.inputs.isEmpty { goBack() }
    }

    func submitCustom() {
        guard let connection = custom.build() else { return }
        customFailure = nil
        let isSameCommand = connection.config.transport == custom.existing?.transport
        if connection.config.transport.commandLine != nil, !isSameCommand {
            review([connection])
        } else {
            Task { await save([connection]) }
        }
    }

    func readImport() {
        importFailure = nil
        do {
            let found = try services.connections.readImport(importText)
            guard !found.connections.isEmpty || !found.problems.isEmpty else {
                importFailure = L("Nenhum servidor neste texto.", "There are no servers in this text.")
                return
            }
            importReview = ImportReview(found, existing: (states ?? []).map(\.config))
        } catch {
            importFailure = error.localizedDescription
        }
    }

    func submitImport() {
        guard let chosen = importReview?.chosen, !chosen.isEmpty else { return }
        if chosen.contains(where: { $0.config.transport.commandLine != nil }) {
            review(chosen)
        } else {
            Task { await save(chosen) }
        }
    }

    /// Nothing that runs code on this Mac is saved before the person has seen the whole command.
    private func review(_ connections: [NewConnection]) {
        commands = connections
        reviewOrigin = page
        go(to: .review)
    }

    func confirmCommands() {
        let connections = commands
        Task { await save(connections) }
    }

    /// Saves what was filled in and leaves, or stays and says what went wrong.
    func save(_ connections: [NewConnection]) async {
        guard !isSaving, !connections.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }
        var saved: [NewConnection] = []
        var failure: String?
        for connection in connections {
            do {
                try await services.connections.save(connection.config, secret: connection.secret)
                saved.append(connection)
            } catch {
                failure = error.localizedDescription
                break
            }
        }
        if let failure {
            fail(failure, saved: Set(saved.map(\.id)))
        } else {
            apply(await services.connections.currentStates())
            leave(after: saved)
        }
    }

    private func fail(_ failure: String, saved: Set<UUID>) {
        if page == .review { go(to: reviewOrigin, back: true) }
        commands = []
        if case .importing = page {
            importFailure = failure
            importReview?.items.removeAll { saved.contains($0.id) }
        } else {
            customFailure = failure
        }
    }

    private func leave(after saved: [NewConnection]) {
        if saved.count == 1, let only = saved.first {
            go(to: .detail(only.id))
        } else {
            go(to: .list, back: true)
            toast = NToastItem(
                L("\(saved.count) conexões adicionadas", "\(saved.count) connections added"), symbol: "checkmark"
            )
        }
    }

    // MARK: Changing

    /// Shows the change at once and saves it in order, even if the screen goes away.
    func change(_ id: UUID, _ edit: (inout ConnectionConfig) -> Void) {
        guard let index = states?.firstIndex(where: { $0.id == id }), var config = states?[index].config else { return }
        let old = config
        edit(&config)
        guard config != old else { return }
        states?[index].config = config
        enqueue(config)
    }

    private func enqueue(_ config: ConnectionConfig, secret: String? = nil) {
        unsaved[config.id] = (config, (unsaved[config.id]?.count ?? 0) + 1)
        let previous = saving
        saving = Task { [connections = services.connections] in
            await previous?.value
            var failure: String?
            do { try await connections.save(config, secret: secret) } catch { failure = error.localizedDescription }
            settle(config.id)
            if let failure {
                toast = NToastItem(failure, symbol: "exclamationmark.triangle")
                apply(await connections.currentStates())
            }
        }
    }

    private func settle(_ id: UUID) {
        guard let pending = unsaved[id] else { return }
        unsaved[id] = pending.count > 1 ? (pending.config, pending.count - 1) : nil
    }

    /// Waits for every change made so far.
    func finishSaving() async { await saving?.value }

    func rename(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        change(id) { $0.name = name }
    }

    func setEnabled(_ isEnabled: Bool, _ id: UUID) { change(id) { $0.isEnabled = isEnabled } }

    /// For the switch of a connection. `Binding(get:set:)` here crashes the compiler of Xcode 26.
    subscript(isEnabled id: UUID) -> Bool {
        get { state(id)?.config.isEnabled ?? false }
        set { setEnabled(newValue, id) }
    }

    func reconnect(_ id: UUID) {
        Task { [connections = services.connections] in await connections.connect(id: id) }
    }

    /// Stops an attempt, such as a sign-in left open in the browser.
    func stop(_ id: UUID) {
        Task { [connections = services.connections] in await connections.disconnect(id: id) }
    }

    func ask(_ question: Question) {
        self.question = question
        isAsking = true
    }

    func confirm(_ id: UUID) {
        switch question {
        case .signOut: signOut(id)
        case .remove: remove(id)
        }
    }

    /// Forgets the sign-in and turns the connection off.
    ///
    /// Tokens are only deleted when the way of signing in changes, so it changes to nothing and back while off.
    func signOut(_ id: UUID) {
        guard var config = state(id)?.config else { return }
        config.isEnabled = false
        if case .header = config.auth {
            enqueue(config, secret: "")
        } else {
            var empty = config
            empty.auth = .none
            enqueue(empty)
            enqueue(config)
        }
        if let index = states?.firstIndex(where: { $0.id == id }) { states?[index].config = config }
    }

    func remove(_ id: UUID) {
        guard let state = state(id) else { return }
        states?.removeAll { $0.id == id }
        let names = Set(state.tools.map(\.name))
        settings.settings.ai.alwaysAllowedTools.removeAll { names.contains($0) }
        go(to: .list, back: true)
        let previous = saving
        saving = Task { [connections = services.connections] in
            await previous?.value
            do {
                try await connections.remove(id: id)
                toast = NToastItem(L("\(state.config.name) removida", "\(state.config.name) removed"))
            } catch {
                toast = NToastItem(error.localizedDescription, symbol: "exclamationmark.triangle")
                apply(await connections.currentStates())
            }
        }
    }

    // MARK: Tools

    func groups(_ state: ConnectionState, matching search: String) -> [ToolPolicies.Group] {
        ToolPolicies.groups(state.tools, in: state.config, known: knownAccess[state.id] ?? [:], matching: search)
    }

    func policy(_ tool: ToolDescriptor, in config: ConnectionConfig) -> ToolPolicy {
        ToolPolicies.current(tool, in: config, alwaysAllowed: settings.settings.ai.alwaysAllowedTools)
    }

    func choose(_ policy: ToolPolicy, for tools: [ToolDescriptor], in id: UUID) {
        var allowed = settings.settings.ai.alwaysAllowedTools
        change(id) { config in
            for tool in tools { ToolPolicies.choose(policy, for: tool, in: &config, alwaysAllowed: &allowed) }
        }
        if allowed != settings.settings.ai.alwaysAllowedTools { settings.settings.ai.alwaysAllowedTools = allowed }
    }

    // MARK: Always allowed

    struct AllowedTool: Identifiable, Equatable {
        var id: String
        var title: String
        /// The connection it belongs to; `nil` for Nocthly's own tools and for connections that are gone.
        var connection: ConnectionConfig?
    }

    var allowedTools: [AllowedTool] {
        settings.settings.ai.alwaysAllowedTools.map { name in
            for state in states ?? [] {
                if let tool = state.tools.first(where: { $0.name == name }) {
                    return AllowedTool(id: name, title: tool.title, connection: state.config)
                }
            }
            return AllowedTool(id: name, title: name)
        }
    }

    func stopAllowing(_ name: String) {
        guard let index = settings.settings.ai.alwaysAllowedTools.firstIndex(of: name) else { return }
        settings.settings.ai.alwaysAllowedTools.remove(at: index)
        toast = NToastItem(L("Vai perguntar de novo", "It will ask again")) { [settings] in
            var names = settings.settings.ai.alwaysAllowedTools
            guard !names.contains(name) else { return }
            names.insert(name, at: min(index, names.count))
            settings.settings.ai.alwaysAllowedTools = names
        }
    }
}
