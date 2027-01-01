import Foundation
import NocthlyCore
import NocthlyDesign
import Observation

/// The connections, the page being shown and everything that can be done with them.
@Observable
final class ConnectionsModel {
    enum Page: Hashable {
        case list
        /// The accounts of the agenda.
        case calendars
        case detail(UUID)
        /// The guide of a service that needs something from the person, or a change of what was given.
        case setup(service: String, connection: UUID?)
        /// A server that is not in the catalogue, being changed.
        case server(UUID)
        /// Commands that will run on this Mac, or several servers, waiting for a yes.
        case review

        var depth: Int {
            switch self {
            case .list: 0
            case .calendars, .detail, .setup(_, nil): 1
            case .setup, .server: 2
            case .review: 3
            }
        }
    }

    let services: AppServices
    let notch: NotchModel
    let settings: SettingsStore
    let catalog: [CatalogEntry]
    let clipboard: any ClipboardReading

    /// `nil` until the first answer.
    private(set) var states: [ConnectionState]?
    private(set) var page = Page.list
    var toast: NToastItem?

    /// The tab the person went to. `nil` until then.
    var chosenTab: Tab?
    var search = "" {
        didSet { if search != oldValue { cursor = nil } }
    }
    /// The search has the keyboard, so what is typed or pasted is for it.
    var isFinding = false
    /// What the arrow keys are on.
    var cursor: ListItem?
    /// The services whose accounts are in sight.
    var opened: Set<String> = []
    /// Waiting for the person. One that is being tried again stays among them until it works, or it would leave from under
    /// the pointer.
    private(set) var needing: Set<UUID> = []

    /// What the current page is filling in. They live here so that going to the review and back loses nothing.
    var setup: SetupModel?
    var server = CustomServerForm()
    var review: ServerReview?
    private(set) var failure: String?
    private(set) var isSaving = false

    /// The field that takes anything, and what it understood.
    var paste = "" {
        didSet { if paste != oldValue { readPaste() } }
    }
    private(set) var pasted = Pasted.nothing
    /// What comes from the field keeps this id, so its logo can travel from the field to the list.
    private(set) var pasteID = UUID()
    /// The person says that the pasted server takes a key.
    var usesKey = false
    var key = ""
    /// What could be pasted, once the person goes to a field.
    private(set) var offer: ClipboardOffer?
    private(set) var offerName: String?

    /// The connection whose name is being written.
    private(set) var renaming: UUID?

    /// What cannot be taken back waits for a yes.
    enum Question { case signOut, remove }
    private(set) var question = Question.remove
    var isAsking = false
    /// The account of the agenda that the question is about.
    var leavingAccount: CalendarAccount?
    /// The account that is getting a calendar by its address.
    var sharingAccount: CalendarAccount.ID?

    /// Connections made now that never worked yet. Giving up on one leaves nothing behind.
    private(set) var fresh: Set<UUID> = []
    /// The ones that have just connected for the first time.
    private(set) var arrived: Set<UUID> = []

    /// Changes on their way to the disk. They win over what the stream says until they get there.
    @ObservationIgnored private var unsaved: [UUID: (config: ConnectionConfig, count: Int)] = [:]
    /// Shown before the manager knows about them.
    @ObservationIgnored private var arriving: [ConnectionState] = []
    /// Hidden before the manager forgets them.
    @ObservationIgnored private var leaving: Set<UUID> = []
    /// The connections that turned out to have the account of a new one, already said.
    @ObservationIgnored private var told: Set<UUID> = []
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var latest: [ConnectionState] = []
    @ObservationIgnored private var reviewOrigin = Page.list

    init(services: AppServices, notch: NotchModel, settings: SettingsStore, clipboard: any ClipboardReading = SystemClipboard()) {
        self.services = services
        self.notch = notch
        self.settings = settings
        self.clipboard = clipboard
        catalog = services.connections.catalog()
        // An account is on its way, and the person comes to see how it goes.
        if let desk = services.calendarDesk, desk.phase != .idle { page = .calendars }
    }

    // MARK: Following

    /// Runs while the screen is visible.
    func watch() async {
        for await states in services.connections.states() { apply(states) }
    }

    func apply(_ new: [ConnectionState]) {
        latest = new
        arriving.removeAll { waiting in new.contains { $0.id == waiting.id } }
        refresh()
    }

    private func refresh() {
        let before = states ?? []
        states = (latest + arriving).filter { !leaving.contains($0.id) }.map { state in
            guard let pending = unsaved[state.id] else { return state }
            var state = state
            state.config = pending.config
            return state
        }
        for state in states ?? [] {
            if ConnectionWords.needsPerson(state) {
                needing.insert(state.id)
            } else if !state.config.isEnabled || state.status.isConnected {
                needing.remove(state.id)
            }
            if fresh.contains(state.id), state.status.isConnected { welcome(state.id) }
        }
        findTwins(before)
        switch page {
        case .detail(let id) where state(id) == nil, .server(let id) where state(id) == nil: go(to: .list)
        default: break
        }
        setup?.follow(state(setup?.connectionID))
    }

    /// Someone signed in to an account that was connected already. The manager gives the sign-in to the connection that has
    /// it, and the new one is gone.
    private func findTwins(_ before: [ConnectionState]) {
        guard let states else { return }
        let twins = states.filter(\.wasThereAlready)
        told.formIntersection(twins.map(\.id))
        guard !twins.isEmpty else { return }
        let gone = fresh.union(setup?.vanished(from: states).map { [$0] } ?? []).filter { id in
            !leaving.contains(id) && !states.contains { $0.id == id }
        }
        guard !gone.isEmpty else { return }
        fresh.subtract(gone)
        // One of before keeps its mark until it connects again.
        let services = Set(before.filter { gone.contains($0.id) }.map(\.config.catalogID))
        let likely = twins.filter { services.contains($0.config.catalogID) }, candidates = likely.isEmpty ? twins : likely
        guard let twin = candidates.first(where: { !told.contains($0.id) }) ?? candidates.first else { return }
        told.insert(twin.id)
        if let id = setup?.connectionID, gone.contains(id) {
            setup?.onDone = nil
            go(to: .list)
        }
        tellOfTwin(twin)
    }

    func tellOfTwin(_ twin: ConnectionState) {
        guard let entry = service(of: twin.config) else { return }
        tab = .connected
        welcome(twin.id)
        let name = twin.config.account ?? twin.config.name
        toast = NToastItem(
            entry.signIn == .oneClick
                ? L("\(name) já estava conectada. Para usar outra, troque de conta no navegador.",
                    "\(name) was already connected. To use another one, switch accounts in the browser.")
                : L("\(name) já estava conectada.", "\(name) was already connected."),
            actionTitle: L("Usar outra", "Use another"), duration: 10
        ) { [weak self] in self?.open(entry) }
    }

    /// A tick for a moment, and from then on it is one more connection.
    private func welcome(_ id: UUID) {
        fresh.remove(id)
        arrived.insert(id)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.4))
            self?.arrived.remove(id)
        }
    }

    func state(_ id: UUID?) -> ConnectionState? { states?.first { $0.id == id } }

    func entry(_ id: String?) -> CatalogEntry? { catalog.first { $0.id == id } }

    /// The service of a connection, only when it really goes to the address in the catalogue.
    func service(of config: ConnectionConfig) -> CatalogEntry? {
        entry(config.catalogID).flatMap { $0.isAt(config.transport) ? $0 : nil }
    }

    /// What to call each account of the services that have more than one.
    var names: ServiceAccounts { ServiceAccounts((states ?? []).map(\.config), catalog: catalog) }

    /// A connection on its own page: the service, unless its name says more.
    func title(_ config: ConnectionConfig) -> String {
        guard let service = service(of: config), ServiceAccounts.isAutomatic(config.name, service: service.name),
            config.account != nil || accounts(of: service).count < 2
        else { return config.name }
        return service.name
    }

    /// The same where nothing else says which of the accounts it is.
    func fullName(_ config: ConnectionConfig) -> String {
        let names = names
        return names.label(of: config.id) == nil ? title(config) : names.fullName(of: config)
    }

    // MARK: Navigation

    func go(to page: Page) { if page != self.page { self.page = page } }

    /// The place the way back leads to. `nil` at the list.
    var back: String? {
        switch page {
        case .list: nil
        case .calendars, .detail: L("Conexões", "Connections")
        case .setup where setup?.canGoBack == true: L("Voltar", "Back")
        case .setup(_, nil): L("Conexões", "Connections")
        case .setup(_, let id?), .server(let id): state(id).map { title($0.config) } ?? L("Voltar", "Back")
        case .review: reviewOrigin == .list ? L("Conexões", "Connections") : L("Voltar", "Back")
        }
    }

    /// One step up. `false` at the list.
    @discardableResult
    func goBack() -> Bool {
        switch page {
        case .detail where renaming != nil:
            renaming = nil
        case .list:
            guard renaming != nil else { return false }
            renaming = nil
        case .review:
            go(to: reviewOrigin)
        case .setup where setup?.goBack() == true:
            break
        case .setup(_, nil):
            leaveSetup()
        case .setup(_, let id?), .server(let id):
            go(to: .detail(id))
        case .calendars, .detail:
            go(to: .list)
        }
        return true
    }

    private func leaveSetup() {
        // One that failed and was left behind would only be in the way. A login still open in the browser goes on.
        switch setup?.phase {
        case .failed: if let id = setup?.connectionID { withdraw(id) }
        case .connecting, .waiting: if let id = setup?.connectionID { fresh.insert(id) }
        case .filling, .done, nil: break
        }
        setup?.onDone = nil
        go(to: .list)
    }

    /// Called when a page is off the screen, so that it does not empty itself while it fades. Nothing typed stays
    /// in memory after that: some of it are keys.
    func pageLeft() {
        failure = nil
        renaming = nil
        if page != .list { search = "" }
        switch page {
        case .list: forgetForms()
        case .calendars, .detail:
            forgetForms()
            clearPaste()
        case .setup, .server, .review: break
        }
    }

    private func forgetForms() {
        setup?.onDone = nil
        setup = nil
        server = CustomServerForm()
        review = nil
    }

    // MARK: The field

    private func readPaste() {
        pasted = PasteReader(catalog: catalog, json: services.connections.readImport).read(paste)
        key = ""
        if case .address(let form) = pasted { usesKey = form.signIn == .key } else { usesKey = false }
        if !paste.isEmpty { offer = nil }
    }

    /// Whether the key a server needs came with the text.
    var hasKey: Bool { if case .address(let form) = pasted { !form.key.isEmpty } else { false } }

    func clearPaste() {
        paste = ""
        pasteID = UUID()
        offer = nil
    }

    /// The person went to a field. Only then is the clipboard looked at.
    func offerClipboard() {
        guard paste.isEmpty else { return }
        offer = clipboard.offer()
        offerName = nil
        // In the list only something that makes sense there is worth showing, and by name.
        if page == .list, case .text(let text) = offer {
            let found = text.count < 20_000 ? PasteReader(catalog: catalog, json: services.connections.readImport).read(text) : .nothing
            if found.isUnderstood { offerName = ConnectionWords.name(found) } else { offer = nil }
        }
    }

    func forgetOffer() { offer = nil }

    func pasteFromClipboard() {
        guard let text = clipboard.text() else { return }
        if let setup { setup.paste = text } else { paste = text }
        offer = nil
    }

    /// The connection of the pasted service or address, when there is one already.
    var pastedMatch: ConnectionState? {
        switch pasted {
        case .service(let entry): states?.first { service(of: $0.config) == entry }
        case .address(let form):
            form.url.flatMap { url in states?.first { ServerReview.isSame($0.config.transport, .http(url: url)) } }
        case .nothing, .unclear, .servers: nil
        }
    }

    /// Return, or the button beside what was understood.
    func submitPaste() {
        if let match = pastedMatch {
            clearPaste()
            show(match)
            return notch.returnKeyboard()
        }
        switch pasted {
        case .nothing, .unclear:
            return
        case .service(let entry):
            clearPaste()
            open(entry)
        case .address(var form):
            if usesKey {
                form.signIn = .key
                if form.key.isEmpty { form.key = key }
            }
            guard var connection = form.build() else { return }
            connection.config.id = pasteID
            connection.config.catalogID = catalog.first { $0.isAt(connection.config.transport) }?.id
            clearPaste()
            add(connection)
        case .servers(let found):
            ask(about: found)
        }
        notch.returnKeyboard()
    }

    /// Its page, or the accounts of its service when there are others to choose from.
    private func show(_ state: ConnectionState) {
        guard let service = service(of: state.config), accounts(of: service).count > 1 else { return go(to: .detail(state.id)) }
        tab = .connected
        opened.insert(service.id)
        go(to: .list)
    }

    /// The other thing to do with a pasted service that is connected already.
    func addPastedAccount() {
        guard case .service(let entry) = pasted else { return }
        clearPaste()
        open(entry)
        notch.returnKeyboard()
    }

    // MARK: Adding

    /// One click is one click: the service goes to the list at once and connects there. The others open their guide.
    func open(_ entry: CatalogEntry) {
        let accounts = accounts(of: entry)
        if let first = accounts.first, !takesAnother(entry) { return go(to: .detail(first.id)) }
        if !accounts.isEmpty { opened.insert(entry.id) }
        forgetForms()
        let form = SetupForm(entry: entry, takenNames: Set((states ?? []).map(\.config.name)))
        if entry.signIn == .oneClick, entry.ways.isEmpty, let connection = form.build() {
            go(to: .list)
            add(connection)
        } else {
            begin(form)
            go(to: .setup(service: entry.id, connection: nil))
            setup?.start()
        }
    }

    private func begin(_ form: SetupForm) {
        let setup = SetupModel(
            form: form, lender: form.existing == nil ? lender(to: form.entry) : nil, connections: services.connections,
            vaults: form.entry.isPerVault ? services.vaults.map { VaultPicker($0, connected: accounts(of: form.entry).map(\.config)) } : nil
        )
        setup.onDone = { [weak self] id in
            Task { [weak self] in
                // Long enough to see the tick.
                try? await Task.sleep(for: .milliseconds(650))
                if let self, self.setup?.connectionID == id, case .setup = page { go(to: .detail(id)) }
            }
        }
        self.setup = setup
    }

    /// One app at Google serves Gmail, Calendar and Drive, and every account of them. One at GitHub serves every account.
    private func lender(to entry: CatalogEntry) -> ConnectionConfig? {
        let able = (states ?? []).filter { state in
            guard case .oauthClient = state.config.auth, service(of: state.config)?.sharesClient(with: entry) == true else { return false }
            // An app the company refused would be refused again.
            if case .failed(let message) = state.status { return Trouble(message) != .key }
            return true
        }
        return (able.first { $0.config.catalogID == entry.id } ?? able.first)?.config
    }

    /// Shows a connection at once and saves it.
    private func add(_ connection: NewConnection) {
        fresh.insert(connection.id)
        tab = .connected
        arriving.append(ConnectionState(config: connection.config, status: .connecting))
        refresh()
        let previous = saving
        saving = Task { [connections = services.connections] in
            await previous?.value
            do {
                try await connections.save(connection.config, secret: connection.secret)
            } catch {
                fresh.remove(connection.id)
                arriving.removeAll { $0.id == connection.id }
                toast = NToastItem(error.localizedDescription, symbol: "exclamationmark.triangle")
            }
            apply(await connections.currentStates())
        }
    }

    // MARK: Review

    /// Nothing that runs code on this Mac is saved before the person has seen the whole command.
    private func ask(about found: ConnectionImport) {
        review = ServerReview(found, existing: (states ?? []).map(\.config))
        failure = nil
        reviewOrigin = page
        go(to: .review)
    }

    /// For the fields of the review.
    subscript(reviewValue id: UUID, at position: Int) -> String {
        get { review?.items.first { $0.id == id }?.variables[position].value ?? "" }
        set {
            guard let index = review?.items.firstIndex(where: { $0.id == id }) else { return }
            review?.items[index].variables[position].value = newValue
        }
    }

    subscript(reviewKey id: UUID) -> String {
        get { review?.items.first { $0.id == id }?.key ?? "" }
        set {
            guard let index = review?.items.firstIndex(where: { $0.id == id }) else { return }
            review?.items[index].key = newValue
        }
    }

    func confirmReview() {
        guard let review, review.isComplete, !isSaving else { return }
        notch.returnKeyboard()
        Task { await save(review.chosen) }
    }

    /// Saves and leaves, or stays and says what went wrong.
    func save(_ connections: [NewConnection]) async {
        guard !isSaving, !connections.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }
        failure = nil
        var saved: Set<UUID> = []
        for connection in connections {
            do {
                try await services.connections.save(connection.config, secret: connection.secret)
                if state(connection.id) == nil { fresh.insert(connection.id) }
                saved.insert(connection.id)
            } catch {
                failure = error.localizedDescription
                // A second try is only about what is left.
                review?.items.removeAll { saved.contains($0.id) }
                return
            }
        }
        apply(await services.connections.currentStates())
        clearPaste()
        if case .server(let id) = page == .review ? reviewOrigin : page { return go(to: .detail(id)) }
        tab = .connected
        go(to: .list)
    }

    // MARK: Changing

    /// - Parameter signIn: what a server turned out to need. A one-click service has no guide that would ask for it, so it
    ///   gets the fields of any other server.
    func edit(_ state: ConnectionState, signIn: CustomServerForm.SignIn? = nil) {
        forgetForms()
        if let entry = service(of: state.config)?.way(of: state.config.auth), !entry.inputs.isEmpty {
            begin(SetupForm(entry: entry, existing: state.config))
            go(to: .setup(service: entry.id, connection: state.id))
        } else {
            server = CustomServerForm(existing: state.config)
            if let signIn { (server.signIn, server.needsClient) = (signIn, signIn == .browser) }
            go(to: .server(state.id))
        }
    }

    /// One-click services have nothing to fill in.
    func canEdit(_ config: ConnectionConfig) -> Bool { service(of: config).map { !$0.way(of: config.auth).inputs.isEmpty } ?? true }

    func submitServer() {
        guard let connection = server.build() else { return }
        notch.returnKeyboard()
        if connection.config.transport.commandLine != nil, connection.config.transport != server.existing?.transport {
            ask(about: ConnectionImport(connections: [connection]))
        } else {
            Task { await save([connection]) }
        }
    }

    /// Shows the change at once and saves it in order, even if the screen goes away.
    func change(_ id: UUID, _ edit: (inout ConnectionConfig) -> Void) {
        guard let old = state(id)?.config else { return }
        var config = old
        edit(&config)
        guard config != old else { return }
        enqueue(config)
    }

    private func enqueue(_ config: ConnectionConfig, secret: String? = nil) {
        unsaved[config.id] = (config, (unsaved[config.id]?.count ?? 0) + 1)
        refresh()
        let previous = saving
        saving = Task { [connections = services.connections] in
            await previous?.value
            var failure: String?
            do { try await connections.save(config, secret: secret) } catch { failure = error.localizedDescription }
            settle(config.id)
            if let failure { toast = NToastItem(failure, symbol: "exclamationmark.triangle") }
            apply(await connections.currentStates())
        }
    }

    private func settle(_ id: UUID) {
        guard let pending = unsaved[id] else { return }
        unsaved[id] = pending.count > 1 ? (pending.config, pending.count - 1) : nil
    }

    /// Waits for every change made so far.
    func finishSaving() async { await saving?.value }

    func startRenaming(_ id: UUID) {
        renaming = id
        notch.write(in: .connections)
    }

    /// - Parameter name: `nil` leaves it as it was, and so does an empty one.
    func finishRenaming(_ id: UUID, as name: String?) {
        renaming = nil
        notch.returnKeyboard()
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !name.isEmpty { change(id) { $0.name = name } }
    }

    /// For a switch. Swift 6.3 crashes on the isolated closures of `Binding(get:set:)`.
    subscript(isEnabled id: UUID) -> Bool {
        get { state(id)?.config.isEnabled ?? false }
        set { change(id) { $0.isEnabled = newValue } }
    }

    /// The one thing to do about a connection that does not work.
    func fix(_ state: ConnectionState) {
        switch ConnectionWords.trouble(state) {
        case .key: edit(state)
        case .asksForKey: edit(state, signIn: .key)
        case .needsClient: edit(state, signIn: .browser)
        case .signIn, .offline, .other, nil: reconnect(state.id)
        }
    }

    func reconnect(_ id: UUID) {
        Task { [connections = services.connections] in await connections.connect(id: id) }
    }

    /// Stops an attempt, such as a sign-in left open in the browser. A connection that never worked goes away with it.
    func stop(_ id: UUID) {
        if fresh.contains(id) {
            withdraw(id)
        } else {
            Task { [connections = services.connections] in await connections.disconnect(id: id) }
        }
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
    }

    func remove(_ id: UUID) {
        guard let name = (state(id)?.config).map(fullName) else { return }
        withdraw(id, saying: L("\(name) removida", "\(name) removed"))
    }

    private func withdraw(_ id: UUID, saying message: String? = nil) {
        fresh.remove(id)
        leaving.insert(id)
        refresh()
        let previous = saving
        saving = Task { [connections = services.connections] in
            await previous?.value
            do {
                try await connections.remove(id: id)
                if let message { toast = NToastItem(message) }
            } catch {
                toast = NToastItem(error.localizedDescription, symbol: "exclamationmark.triangle")
            }
            arriving.removeAll { $0.id == id }
            leaving.remove(id)
            apply(await connections.currentStates())
        }
    }

    // MARK: Tools

    func choose(_ policy: ToolPolicy, for tools: [ToolDescriptor], in id: UUID) {
        change(id) { config in
            for tool in tools { ToolPolicies.choose(policy, for: tool, in: &config) }
        }
    }

    /// For the choice of a whole group. `nil` is a group whose tools differ, and cannot be chosen.
    subscript(policy access: ToolAccess, in id: UUID) -> ToolPolicy? {
        get { state(id).flatMap { ToolPolicies.shared(tools(access, in: $0), in: $0.config) } }
        set {
            guard let newValue, let before = state(id) else { return }
            let tools = tools(access, in: before)
            let wasMixed = ToolPolicies.shared(tools, in: before.config) == nil
            choose(newValue, for: tools, in: id)
            // Exceptions made one by one are gone, or things that asked now do not.
            guard wasMixed || (newValue == .allow && access != .read), state(id)?.config != before.config else { return }
            toast = NToastItem("\(ConnectionWords.group(access)): \(ConnectionWords.policy(newValue).lowercased())") { [weak self] in
                self?.change(id) { config in
                    for key in tools.map(ToolPolicies.key) { config.policies[key] = before.config.policies[key] }
                }
            }
        }
    }

    /// For the choice of one tool, by its name.
    subscript(tool name: String, in id: UUID) -> ToolPolicy {
        get {
            guard let state = state(id), let tool = state.tools.first(where: { $0.name == name }) else { return .ask }
            return ToolPolicies.current(tool, in: state.config)
        }
        set { choose(newValue, for: state(id)?.tools.filter { $0.name == name } ?? [], in: id) }
    }

    private func tools(_ access: ToolAccess, in state: ConnectionState) -> [ToolDescriptor] {
        ToolPolicies.groups(state.tools).first { $0.access == access }?.tools ?? []
    }

    // MARK: Trying

    func examples(for state: ConnectionState) -> [String] {
        ConnectionWords.examples(service(of: state.config)?.id, name: title(state.config))
    }

    func tryOut(_ question: String) {
        services.handoff.ask(AssistantDraft(text: question, sendsNow: true), in: notch)
    }
}
