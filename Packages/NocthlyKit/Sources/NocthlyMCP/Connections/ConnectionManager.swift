import Foundation
import MCP
import NocthlyCore

/// The app's MCP client: keeps the saved connections open, and offers their tools under one set of names.
public actor ConnectionManager: ConnectionManaging {
    /// Stands for a program's environment value in everything this type stores or publishes. The value itself is
    /// in the keychain. Saving a config with it keeps the value that is there.
    public static let hiddenValue = "••••••"

    /// How often a connection is tried before its error is shown, and the wait before each new try.
    struct Retry: Sendable {
        var attempts = 5
        var delay: @Sendable (Int) -> Duration = { .seconds(1 << min($0 - 1, 5)) }
        /// Working for this long makes the next loss a new problem.
        var stableAfter: Duration = .seconds(60)
    }

    private struct Entry {
        var config: ConnectionConfig
        var status = ConnectionStatus.disconnected
        var tools: [ServerTool] = []
        var session: ServerSession?
        var run: Task<Void, Never>?
        /// Tells the current run from the ones it replaced.
        var generation = 0
        /// Happens when the current try ends, one way or the other.
        var settled = Once()
        var needsSignIn = false
        /// What a refused call would need, until the person is asked for it.
        var missingScopes: Set<String> = []
        /// Where the current run keeps its tokens.
        var tokens: SecretTokenStorage?
        /// It failed for a reason that may be gone by now.
        var mayRecover = false
        var listing = 0
        /// Its key or its sign-in changed since the service was asked whose it is.
        var hasNewSignIn = false
        /// It was added now, and has not worked yet.
        var isNew = false
        var wasThereAlready = false
        /// Whose it was, and what its tools were called, until somebody says whose it is now.
        var former: (account: String, toolKey: String?)?
    }

    private struct NamedTool {
        var connectionID: UUID
        var tool: ServerTool
        var descriptor: ToolDescriptor
        var isBlocked: Bool
    }

    private let repository: any ConnectionsRepository
    private let secrets: any SecretStore
    private let approvals: any ApprovalRequesting
    private let reservedToolNames: Set<String>
    private let clientVersion: String
    private nonisolated let registration: ServiceRegistration
    private let confirmCertificate: @Sendable (LocalCertificateRequest) async -> Bool
    private let openURL: @Sendable (URL) async -> Void
    private let opener: LinkOpener
    private let retry: Retry

    private var entries: [UUID: Entry] = [:]
    private var order: [UUID] = []
    private var named: [NamedTool] = []
    private var loading: Task<([ConnectionConfig], Set<String>), any Error>?
    private var isLoaded = false
    /// Every `toolKey` that was ever given.
    private var usedKeys: Set<String> = []

    private nonisolated let snapshot = MutexBox<[ConnectionState]>([])
    private nonisolated let broadcaster = ChangeBroadcaster<[ConnectionState]>()

    /// - Parameters:
    ///   - approvals: Asked before a tool that an MCP App view calls does more than read.
    ///   - reservedToolNames: The names of the app's own tools, which no server may take.
    ///   - registration: The apps this copy came with, for services that would ask for one.
    ///   - confirmCertificate: Shows the fingerprint of a local server's certificate. `false` refuses it.
    ///   - openURL: Opens the sign-in page in the default browser.
    public init(
        repository: any ConnectionsRepository, secrets: any SecretStore, approvals: any ApprovalRequesting,
        reservedToolNames: Set<String> = [], clientVersion: String = "1.0", registration: ServiceRegistration = .init(),
        confirmCertificate: @escaping @Sendable (LocalCertificateRequest) async -> Bool,
        openURL: @escaping @Sendable (URL) async -> Void
    ) {
        self.init(
            repository: repository, secrets: secrets, approvals: approvals, reservedToolNames: reservedToolNames,
            clientVersion: clientVersion, registration: registration, confirmCertificate: confirmCertificate, openURL: openURL,
            opener: .live(), retry: Retry()
        )
    }

    init(
        repository: any ConnectionsRepository, secrets: any SecretStore, approvals: any ApprovalRequesting,
        reservedToolNames: Set<String> = [], clientVersion: String = "1.0", registration: ServiceRegistration = .init(),
        confirmCertificate: @escaping @Sendable (LocalCertificateRequest) async -> Bool,
        openURL: @escaping @Sendable (URL) async -> Void, opener: LinkOpener, retry: Retry
    ) {
        self.repository = repository
        self.secrets = secrets
        self.approvals = approvals
        self.reservedToolNames = reservedToolNames
        self.clientVersion = clientVersion
        self.registration = registration
        self.confirmCertificate = confirmCertificate
        self.openURL = openURL
        self.opener = opener
        self.retry = retry
    }

    // MARK: Lifecycle

    /// Reads the saved connections and starts connecting the enabled ones. Returns without waiting for them.
    /// Never opens the browser: a connection that needs a sign-in shows it in its status.
    public func start() async throws {
        try await load()
        for id in order {
            guard let entry = entries[id], entry.config.isEnabled, entry.run == nil, entry.session == nil else { continue }
            begin(id, isInteractive: false)
        }
    }

    /// Tries again the connections that gave up on a server they could not reach. Call it when the Mac wakes or the
    /// network returns. Never opens the browser.
    public func retryFailed() async {
        for id in order {
            guard let entry = entries[id], entry.config.isEnabled, entry.mayRecover else { continue }
            begin(id, isInteractive: false)
        }
    }

    /// Closes every connection and ends the programs behind them. Call it before the app quits.
    public func stop() async {
        await withTaskGroup(of: Void.self) { group in
            for id in order {
                let run = end(id, status: .disconnected)
                group.addTask { await run?.value }
            }
        }
        publish()
    }

    private func load() async throws {
        guard !isLoaded else { return }
        let task = loading ?? Task { [repository] in
            (try await repository.connections(), try await repository.usedToolKeys())
        }
        loading = task
        do {
            var (saved, used) = try await task.value
            guard !isLoaded else { return }
            isLoaded = true
            let keys = ToolRules.keys(ofSaved: saved)
            usedKeys = used.union(keys.values)
            for index in saved.indices {
                saved[index].toolKey = saved[index].toolKey ?? keys[saved[index].id]
                entries[saved[index].id] = Entry(config: saved[index])
                order.append(saved[index].id)
            }
            publish()
            // From now on their order means nothing.
            for config in saved where keys[config.id] != nil { try? await repository.save(config) }
        } catch {
            loading = nil
            throw error
        }
    }

    private func newKey(for config: ConnectionConfig) -> String {
        let key = ToolRules.newKey(for: config, isTaken: usedKeys.contains)
        usedKeys.insert(key)
        return key
    }

    // MARK: Catalog

    public nonisolated func catalog() -> [CatalogEntry] { ConnectionCatalog.entries(registration) }

    public nonisolated func readImport(_ text: String) throws -> ConnectionImport { try .parse(text) }

    // MARK: State

    public nonisolated func states() -> AsyncStream<[ConnectionState]> {
        broadcaster.stream(startingWith: snapshot.withLock { $0 })
    }

    public func currentStates() async -> [ConnectionState] {
        try? await load()
        return snapshot.withLock { $0 }
    }

    /// Names the tools again and tells everyone. Call it after any change to `entries` or `order`.
    private func publish() {
        var taken = reservedToolNames
        named = []
        let states = order.compactMap { id -> ConnectionState? in
            guard let entry = entries[id] else { return nil }
            let key = entry.config.toolKey ?? ToolRules.service(of: entry.config)
            let isTrusted = ConnectionCatalog.isTrusted(entry.config)
            var descriptors: [ToolDescriptor] = []
            for tool in entry.tools {
                let name = ToolRules.name(key: key, tool: tool.name, connectionID: id, isTaken: taken.contains)
                taken.insert(name)
                let access = ToolRules.access(
                    annotated: tool.annotated, policy: entry.config.policies[tool.name], isTrusted: isTrusted
                )
                let descriptor = ToolDescriptor(
                    name: name, title: tool.title, description: tool.description, inputSchema: tool.inputSchema,
                    access: access ?? tool.annotated, origin: .connection(id: id, toolName: tool.name),
                    appResourceURI: tool.appResourceURI, declaredAccess: tool.annotated
                )
                descriptors.append(descriptor)
                named.append(NamedTool(connectionID: id, tool: tool, descriptor: descriptor, isBlocked: access == nil))
            }
            return ConnectionState(
                config: entry.config, status: entry.status, tools: descriptors, wasThereAlready: entry.wasThereAlready
            )
        }
        let isNew = snapshot.withLock { current in
            defer { current = states }
            return current != states
        }
        if isNew { broadcaster.send(states) }
    }

    // MARK: Editing

    /// Saves the connection, and connects it in the background when it is new, was turned on, or changed in a way
    /// the server would notice. The person is here, so the browser may open. Follow the status in `states()`.
    ///
    /// A key belongs to the server it was given for: a config with another address needs `secret` again. Whose account it is
    /// and the names of its tools are not for whoever saves to say.
    public func save(_ config: ConnectionConfig, secret: String?) async throws {
        try await load()
        var config = config
        config.name = config.name.trimmingCharacters(in: .whitespacesAndNewlines)
        try ConnectionRules.validate(config)
        let id = config.id
        let old = entries[id]?.config
        let environment = try storedEnvironment(for: config)
        config = Self.hidingEnvironment(of: config)
        config.toolKey = old?.toolKey ?? newKey(for: config)

        let hasMoved = old.map { !ConnectionRules.isSameServer($0, config) } ?? false
        let hasOtherSignIn = hasMoved || old.map { $0.auth != config.auth } ?? false
        // Which vault it is, only the person who chose it can say.
        let vault = ConnectionCatalog.entry(id: config.catalogID)?.isPerVault == true ? config.account : nil
        config.account = vault ?? (hasMoved ? nil : old?.account)
        let given = secret ?? (old?.auth == config.auth ? nil : registration.secret(for: config))
        let secret = try given.map { try self.secret($0, for: config, hasMoved: hasMoved) }
        do {
            if hasOtherSignIn {
                await entries[id]?.tokens?.close()
                entries[id]?.missingScopes = []
                try secrets.setSecret(nil, for: SecretKey.tokens(id))
            }
            if hasMoved {
                try secrets.setSecret(nil, for: SecretKey.certificate(id))
                try secrets.setSecret(nil, for: SecretKey.secret(id))
            }
            if let secret { try secrets.setSecret(secret.isEmpty ? nil : secret, for: SecretKey.secret(id)) }
            if let environment { try secrets.setSecret(environment.text, for: SecretKey.environment(id)) }
            try await repository.save(config)
        } catch {
            if old == nil { for key in SecretKey.all(id) { try? secrets.setSecret(nil, for: key) } }
            throw error
        }

        if entries[id] == nil {
            entries[id] = Entry(config: config, isNew: true)
            order.append(id)
        } else {
            entries[id]?.config = config
        }
        if old == nil || hasOtherSignIn || secret != nil { entries[id]?.hasNewSignIn = true }
        let needsNewLink = old == nil || old?.transport != config.transport || old?.auth != config.auth
            || secret != nil || environment?.isChange == true
        if !config.isEnabled {
            end(id, status: .disconnected)
        } else if needsNewLink || old?.isEnabled == false {
            end(id, status: .disconnected)
            begin(id, isInteractive: true)
        }
        publish()
    }

    public func save(_ config: ConnectionConfig, clientOf other: UUID) async throws {
        try await load()
        guard let lender = entries[other]?.config, ConnectionCatalog.sharesClient(config, lender) else { throw ConnectionError.missingSecret }
        try await save(config, secret: try secrets.secret(for: SecretKey.secret(other)))
    }

    public func remove(id: UUID) async throws {
        try await load()
        let run = end(id, status: .disconnected)
        let tokens = entries[id]?.tokens
        publish()
        // What the run or a call still saves would outlive the connection.
        await tokens?.close()
        await run?.value
        // The secrets go first: while one of them resists, the connection stays listed and can be removed again.
        var failure: (any Error)?
        for key in SecretKey.all(id) {
            do { try secrets.setSecret(nil, for: key) } catch { failure = error }
        }
        if let failure { throw failure }
        try await repository.delete(id: id)
        entries[id] = nil
        order.removeAll { $0 == id }
        publish()
    }

    /// A new key for the same server goes on with the other headers that came with the old one.
    private func secret(_ given: String, for config: ConnectionConfig, hasMoved: Bool) throws -> String {
        guard case .header = config.auth else { return given.trimmingCharacters(in: .whitespacesAndNewlines) }
        var secret = HeaderSecret(given)
        if !secret.key.isEmpty, secret.others.isEmpty, !hasMoved, let old = try secrets.secret(for: SecretKey.secret(config.id)) {
            secret.others = HeaderSecret(old).others
        }
        return secret.text
    }

    private func storedEnvironment(for config: ConnectionConfig) throws -> (text: String?, isChange: Bool)? {
        guard case .stdio(_, _, let given) = config.transport else { return nil }
        let stored = try environment(of: config.id)
        let merged = given.reduce(into: [String: String]()) { merged, pair in
            merged[pair.key] = pair.value == Self.hiddenValue ? stored[pair.key] : pair.value
        }
        guard !merged.isEmpty else { return (nil, !stored.isEmpty) }
        return (String(decoding: try JSONEncoder().encode(merged), as: UTF8.self), merged != stored)
    }

    private func environment(of id: UUID) throws -> [String: String] {
        guard let text = try secrets.secret(for: SecretKey.environment(id)) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: Data(text.utf8))) ?? [:]
    }

    private static func hidingEnvironment(of config: ConnectionConfig) -> ConnectionConfig {
        guard case .stdio(let command, let arguments, let environment) = config.transport else { return config }
        var config = config
        config.transport = .stdio(
            command: command, arguments: arguments, environment: environment.mapValues { _ in hiddenValue }
        )
        return config
    }

    // MARK: Connecting

    /// Returns when the connection works, fails, or the task is cancelled.
    public func connect(id: UUID) async {
        try? await load()
        guard let entry = entries[id] else { return }
        if entry.session == nil {
            end(id, status: .disconnected)
            begin(id, isInteractive: true)
        }
        await entries[id]?.settled.wait()
    }

    /// Closes the connection until the next `connect` or launch.
    public func disconnect(id: UUID) async {
        try? await load()
        let run = end(id, status: .disconnected)
        publish()
        await run?.value
    }

    private func begin(_ id: UUID, isInteractive: Bool) {
        guard var entry = entries[id] else { return }
        entry.generation += 1
        entry.settled = Once()
        entry.status = .connecting
        entry.listing = 0
        entry.mayRecover = false
        entry.wasThereAlready = false
        let generation = entry.generation
        let previous = entry.run
        entry.run = Task {
            // Two programs of the same connection must not overlap.
            await previous?.value
            await self.keepConnected(id, generation: generation, isInteractive: isInteractive)
        }
        entries[id] = entry
        publish()
    }

    /// Cancels the current run and returns it. Whoever waits for it knows the connection is closed.
    @discardableResult
    private func end(_ id: UUID, status: ConnectionStatus) -> Task<Void, Never>? {
        entries[id]?.mayRecover = false
        guard let run = entries[id]?.run else {
            entries[id]?.status = status
            return nil
        }
        run.cancel()
        entries[id]?.generation += 1
        entries[id]?.session = nil
        entries[id]?.tools = []
        entries[id]?.status = status
        entries[id]?.settled.happen()
        return run
    }

    private func isCurrent(_ id: UUID, _ generation: Int) -> Bool {
        entries[id]?.generation == generation && !Task.isCancelled
    }

    private func keepConnected(_ id: UUID, generation: Int, isInteractive: Bool) async {
        var failures = 0
        // The person who pressed the button sees the first error. Nobody waits for the background tries.
        var attempts = isInteractive ? 1 : retry.attempts
        var isInteractive = isInteractive
        while isCurrent(id, generation) {
            let failure: ConnectionFailure
            do {
                let session = try await open(id, generation: generation, isInteractive: isInteractive)
                guard isCurrent(id, generation) else { return await session.close() }
                let start = ContinuousClock.now
                let error = await session.waitUntilClosed()
                let explained = await session.explain(error ?? MCPError.connectionClosed)
                await session.close()
                guard isCurrent(id, generation) else { return }
                entries[id]?.session = nil
                entries[id]?.tools = []
                // A call that noticed the loss first is already waiting for the next try.
                if entries[id]?.settled.hasHappened == true { entries[id]?.settled = Once() }
                if ContinuousClock.now - start >= retry.stableAfter { failures = 0 }
                // The loss counts as a failure too, so that a server that drops every connection is given up on.
                attempts = retry.attempts + 1
                isInteractive = false
                failure = ConnectionFailure(explained)
            } catch {
                guard isCurrent(id, generation) else { return }
                failure = ConnectionFailure(error)
            }
            failures += 1
            // Only the person can open the Keychain, and then `retryFailed` comes.
            guard failure.canRetry, failures < attempts, !(failure.error is SecretsClosed) else { return fail(id, failure) }
            set(id, .connecting)
            try? await Task.sleep(for: retry.delay(failures))
        }
    }

    private func fail(_ id: UUID, _ failure: ConnectionFailure) {
        guard let auth = entries[id]?.config.auth else { return }
        entries[id]?.needsSignIn = failure.needsSignIn
        entries[id]?.mayRecover = failure.canRetry
        set(id, .failed(message: failure.message(auth: auth)))
        entries[id]?.settled.happen()
    }

    private func set(_ id: UUID, _ status: ConnectionStatus) {
        entries[id]?.status = status
        publish()
    }

    /// One try. On success the entry holds the session.
    private func open(_ id: UUID, generation: Int, isInteractive: Bool) async throws -> ServerSession {
        guard let entry = entries[id] else { throw CancellationError() }
        set(id, .connecting)
        let request = try linkRequest(entry, generation: generation, isInteractive: isInteractive)
        let link = try await opener.open(request)
        let (session, tools) = try await ServerSession.open(link, clientVersion: clientVersion) { [weak self] in
            await self?.toolsChanged(id, generation: generation)
        }
        guard isCurrent(id, generation) else { return session }
        if entries[id]?.hasNewSignIn == true {
            do { try await recognize(id, generation: generation, session: session, tools: tools) } catch {
                await session.close()
                throw error
            }
            guard isCurrent(id, generation) else { return session }
        }
        let hasChangedMeanwhile = entries[id]?.listing != 0
        entries[id]?.listing = 0
        entries[id]?.needsSignIn = false
        entries[id]?.session = session
        entries[id]?.tools = tools
        entries[id]?.isNew = false
        set(id, .connected(toolCount: tools.count { $0.isVisibleToModel }))
        entries[id]?.settled.happen()
        await keep(request.missingScopes, for: id)
        if entries[id]?.config.account == nil { await learnAccount(of: id, generation: generation, session: session, tools: tools) }
        if hasChangedMeanwhile { Task { await self.toolsChanged(id, generation: generation) } }
        return session
    }

    /// The next renewal of an own client's token asks for what the connection lists, and would lose the rest.
    private func keep(_ scopes: Set<String>, for id: UUID) async {
        guard var config = entries[id]?.config, case .oauthClient(let clientID, let known) = config.auth, !known.isEmpty,
            !scopes.isSubset(of: known)
        else { return }
        config.auth = .oauthClient(clientID: clientID, scopes: known + scopes.subtracting(known).sorted())
        entries[id]?.config = config
        publish()
        try? await repository.save(config)
    }

    private func linkRequest(_ entry: Entry, generation: Int, isInteractive: Bool) throws -> LinkRequest {
        let config = entry.config
        let id = config.id
        var environment: [String: String] = [:]
        if case .stdio(_, _, let named) = config.transport, !named.isEmpty {
            let stored = try self.environment(of: id)
            // A value that is not hidden was written by something else, such as an import into the database.
            environment = named.reduce(into: [:]) { all, pair in
                all[pair.key] = pair.value == Self.hiddenValue ? stored[pair.key] : pair.value
            }
        }
        let tokens = SecretTokenStorage(secrets: secrets, connectionID: id)
        entries[id]?.tokens = tokens
        // Asked once: whoever says no goes on with what they agreed to before.
        let missingScopes = isInteractive ? entry.missingScopes : []
        if isInteractive { entries[id]?.missingScopes = [] }
        var signsInFirst = entry.needsSignIn
        if case .oauthClient = config.auth { signsInFirst = true }
        return LinkRequest(
            config: config, secret: try secrets.secret(for: SecretKey.secret(id)), environment: environment,
            tokens: tokens, isInteractive: isInteractive,
            signsInFirst: signsInFirst, missingScopes: missingScopes, openURL: openURL,
            onWaiting: { [weak self] isWaiting in
                await self?.signingIn(id, generation: generation, isWaiting: isWaiting)
            },
            onMissingScopes: { [weak self] scopes in await self?.missesScopes(scopes, for: id, generation: generation) },
            confirmedCertificate: { [weak self] url in
                guard let self else { throw CancellationError() }
                return try await self.confirmedCertificate(of: id, at: url, isInteractive: isInteractive)
            }
        )
    }

    private func missesScopes(_ scopes: Set<String>, for id: UUID, generation: Int) {
        guard entries[id]?.generation == generation else { return }
        entries[id]?.missingScopes = scopes
    }

    private func signingIn(_ id: UUID, generation: Int, isWaiting: Bool) {
        guard entries[id]?.generation == generation else { return }
        if isWaiting { entries[id]?.hasNewSignIn = true }
        set(id, isWaiting ? .authorizing : .connecting)
    }

    private func toolsChanged(_ id: UUID, generation: Int) async {
        guard entries[id]?.generation == generation else { return }
        entries[id]?.listing += 1
        guard let session = entries[id]?.session, let ticket = entries[id]?.listing,
            let tools = try? await session.listTools(),
            // A newer notice has asked again.
            entries[id]?.generation == generation, entries[id]?.listing == ticket, entries[id]?.session != nil
        else { return }
        entries[id]?.listing = 0
        entries[id]?.tools = tools
        set(id, .connected(toolCount: tools.count { $0.isVisibleToModel }))
    }

    // MARK: Accounts

    /// Finds out whose account someone just signed in to, before anything can be done with it.
    ///
    /// Another connection may have it already. One that was just added then gives it the sign-in and leaves, which also
    /// repairs one that had lost its own. An older one keeps its place and asks for the account it had.
    private func recognize(_ id: UUID, generation: Int, session: ServerSession, tools: [ServerTool]) async throws {
        guard let lookup = entries[id].flatMap({ AccountLookup.of($0.config) }), !isBlocked(lookup, for: id) else { return }
        let account = await session.account(lookup, tools: tools)
        guard isCurrent(id, generation), var config = entries[id]?.config else { return }
        entries[id]?.hasNewSignIn = false
        let old = config.account
        if let account, account.lowercased() != old?.lowercased(), let twin = try twin(of: id, account: account, lookup: lookup) {
            if entries[id]?.isNew == true {
                end(id, status: .connecting)
                Task { await self.hand(id, over: twin) }
                return
            }
            // Nothing of the other account stays here, or the next try would take it for the one that belongs here.
            entries[id]?.hasNewSignIn = true
            await entries[id]?.tokens?.close()
            try secrets.setSecret(nil, for: SecretKey.tokens(id))
            if case .header = config.auth { try secrets.setSecret(nil, for: SecretKey.secret(id)) }
            throw ConnectionError.accountInUse(account)
        }
        // Better no name than the wrong one.
        guard account != old else { return }
        config.account = account
        // The names an old conversation knows are of the account it talked to. When nobody says whose this one is, it may be another.
        if let old, account?.lowercased() != old.lowercased() {
            entries[id]?.former = account == nil ? (old, config.toolKey) : nil
            config.toolKey = newKey(for: config)
        }
        entries[id]?.config = config
        try? await repository.save(config)
    }

    /// The same for a connection from before accounts had names. It works already, so it only gets its name.
    private func learnAccount(of id: UUID, generation: Int, session: ServerSession, tools: [ServerTool]) async {
        guard let lookup = entries[id].flatMap({ AccountLookup.of($0.config) }), !isBlocked(lookup, for: id),
            let account = await session.account(lookup, tools: tools),
            isCurrent(id, generation), var config = entries[id]?.config, config.account == nil
        else { return }
        config.account = account
        // It only did not answer before. The old names were not given to anyone else.
        if let former = entries[id]?.former, former.account.lowercased() == account.lowercased() { config.toolKey = former.toolKey }
        entries[id]?.former = nil
        entries[id]?.config = config
        publish()
        try? await repository.save(config)
    }

    private func isBlocked(_ lookup: AccountLookup, for id: UUID) -> Bool {
        guard case .tool(let name, _) = lookup.way else { return false }
        return entries[id]?.config.policies[name] == .block
    }

    private func twin(of id: UUID, account: String, lookup: AccountLookup) throws -> UUID? {
        guard let config = entries[id]?.config else { return nil }
        let key = lookup.isWhole ? nil : try secrets.secret(for: SecretKey.secret(id))
        return try order.first { other in
            guard other != id, let candidate = entries[other]?.config, candidate.catalogID == config.catalogID,
                ConnectionCatalog.isTrusted(candidate), candidate.account?.lowercased() == account.lowercased()
            else { return false }
            // The same key gives the same access, whatever the service can tell apart.
            return try lookup.isWhole || key != nil && key == secrets.secret(for: SecretKey.secret(other))
        }
    }

    private func hand(_ id: UUID, over other: UUID) async {
        guard let auth = entries[id]?.config.auth, var config = entries[other]?.config else { return }
        let run = end(other, status: .connecting)
        // What the old sign-in still saves would replace the new one.
        await entries[other]?.tokens?.close()
        await run?.value
        config.auth = auth
        config.isEnabled = true
        do {
            for key in [SecretKey.secret, SecretKey.tokens] { try secrets.setSecret(try secrets.secret(for: key(id)), for: key(other)) }
            entries[other]?.config = config
            try await repository.save(config)
        } catch {
            // It is there, and asks for a sign-in by itself if it needs one.
        }
        begin(other, isInteractive: false)
        for id in entries.keys { entries[id]?.wasThereAlready = id == other }
        publish()
        do { try await remove(id: id) } catch { fail(id, ConnectionFailure(ConnectionError.accountInUse(config.account ?? config.name))) }
    }

    // MARK: Certificates

    private func confirmedCertificate(of id: UUID, at url: URL, isInteractive: Bool) async throws -> String {
        #if canImport(Security)
        let found = try await LocalCertificate.readFingerprint(at: url)
        return try await confirm(found, for: id, at: url, isInteractive: isInteractive)
        #else
        throw ConnectionError.certificateUnavailable
        #endif
    }

    func confirm(_ found: String, for id: UUID, at url: URL, isInteractive: Bool) async throws -> String {
        let known = try secrets.secret(for: SecretKey.certificate(id))
        if let known, LocalCertificate.matches(known, found) { return found }
        guard isInteractive, LocalCertificate.isEligible(url), let entry = entries[id] else {
            throw ConnectionError.certificateNotTrusted
        }
        let isAccepted = await confirmCertificate(LocalCertificateRequest(
            connectionName: entry.config.name, address: "127.0.0.1:\(url.port ?? 443)",
            fingerprint: LocalCertificate.formatted(found), isChange: known != nil
        ))
        try Task.checkCancellation()
        guard isAccepted else { throw ConnectionError.certificateNotTrusted }
        try secrets.setSecret(found, for: SecretKey.certificate(id))
        return found
    }

    // MARK: Tools

    /// The tools of the connected servers that a model may use.
    public func tools() async -> [ToolDescriptor] {
        named.filter { !$0.isBlocked && $0.tool.isVisibleToModel }.map(\.descriptor)
    }

    /// Runs a tool of a server. Ask for approval first when its access is not `read`, unless the person allowed it.
    public func call(_ call: ToolCall) async throws -> ToolResult {
        guard let tool = named.first(where: { $0.descriptor.name == call.name && $0.tool.isVisibleToModel }) else {
            return .text(describe(ConnectionError.toolUnavailable(call.name)), callID: call.id, isError: true)
        }
        guard !tool.isBlocked else {
            return .text(describe(ConnectionError.toolBlocked(call.name)), callID: call.id, isError: true)
        }
        do {
            let result = try await run(tool.tool.name, arguments: call.arguments, connectionID: tool.connectionID, callID: call.id)
            // The view of a tool reads the result as the server wrote it.
            return tool.descriptor.appResourceURI == nil ? InlinePictures.taken(from: result) : result
        } catch let error as CancellationError {
            throw error
        } catch {
            var text = describe(error, id: tool.connectionID)
            // Twice is worse than never: an event with its invitations, a message, an issue.
            if tool.descriptor.access != .read, ConnectionFailure(error).mayHaveArrived {
                text += " " + L("A ação pode ter sido feita: confira antes de repetir.", "The action may have been done: check before trying again.")
            }
            return .text(text, callID: call.id, isError: true)
        }
    }

    private func run(_ tool: String, arguments: JSONValue, connectionID id: UUID, callID: String) async throws -> ToolResult {
        guard let arguments = arguments.isNull ? [:] : arguments.objectValue else { throw ConnectionError.invalidArguments }
        let values = arguments.mapValues(Value.init)
        guard let entry = entries[id] else { throw ConnectionError.unknownConnection }
        guard let session = entry.session else { throw ConnectionError.notConnected(entry.config.name) }
        do {
            return ToolResult(callID: callID, try await session.call(tool, arguments: values))
        } catch {
            try Task.checkCancellation()
            let failure = ConnectionFailure(error)
            guard isCurrentSession(session, of: id) else { throw failure.error }
            if failure.needsSignIn {
                end(id, status: .disconnected)
                fail(id, failure)
                throw failure.error
            }
            guard failure.isBrokenLink else { throw failure.error }
            // Closing it makes the run connect again.
            let settled = renewSettled(id)
            await session.close()
            // The server refused the session before looking at the call, so it is safe to send again.
            guard (failure.error as? HTTPStatusError)?.isSessionExpired == true else { throw failure.error }
            guard await settled.wait(atMost: .seconds(30)), let session = entries[id]?.session else {
                throw ConnectionError.notConnected(entry.config.name)
            }
            return ToolResult(callID: callID, try await session.call(tool, arguments: values))
        }
    }

    private func isCurrentSession(_ session: ServerSession, of id: UUID) -> Bool {
        entries[id]?.session?.client === session.client
    }

    private func renewSettled(_ id: UUID) -> Once {
        let settled = Once()
        entries[id]?.settled = settled
        entries[id]?.session = nil
        return settled
    }

    private func describe(_ error: any Error, id: UUID? = nil) -> String {
        let failure = ConnectionFailure(error)
        // What a tool's own server says about a bad call is what the model needs to fix it.
        if let error = failure.error as? MCPError {
            switch error {
            case .invalidParams(let detail?), .invalidRequest(let detail?), .internalError(let detail?): return detail
            case .serverError(_, let message, _): return message
            default: break
            }
        }
        return failure.message(auth: id.flatMap { entries[$0]?.config.auth } ?? .none, during: .calling)
    }

    // MARK: MCP Apps

    public func appResource(uri: String, connectionID: UUID) async throws -> AppResource {
        guard let entry = entries[connectionID] else { throw ConnectionError.unknownConnection }
        guard let session = entry.session else { throw ConnectionError.notConnected(entry.config.name) }
        let content = try await session.client.readAppResource(uri: uri)
        return AppResource(
            html: content.html, connectDomains: content.ui?.csp?.connectDomains ?? [],
            resourceDomains: content.ui?.csp?.resourceDomains ?? [], prefersBorder: content.ui?.prefersBorder ?? true
        )
    }

    public func callFromApp(tool: String, arguments: JSONValue, connectionID: UUID) async throws -> ToolResult {
        guard let found = named.first(where: { $0.connectionID == connectionID && $0.tool.name == tool }),
            found.tool.isCallableFromApp
        else { throw ConnectionError.toolUnavailable(tool) }
        guard !found.isBlocked else { throw ConnectionError.toolBlocked(tool) }
        let callID = UUID().uuidString
        if asksFirst(found) {
            let call = ToolCall(id: callID, name: found.descriptor.name, arguments: arguments)
            let accounts = ServiceAccounts(order.compactMap { entries[$0]?.config }, catalog: ConnectionCatalog.entries)
            let decision = await approvals.decide(ApprovalRequest(
                tool: found.descriptor, call: call, destination: entries[connectionID].map { accounts.service(of: $0.config) } ?? "",
                account: accounts.label(of: connectionID)
            ))
            try Task.checkCancellation()
            switch decision {
            case .deny:
                return .text(L("A pessoa recusou esta ação.", "The person declined this action."), callID: callID, isError: true)
            case .allowAlways where found.descriptor.access != .destructive:
                try? await setPolicy(.allow, for: tool, of: connectionID)
            case .allowOnce, .allowAlways:
                break
            }
        }
        return try await run(tool, arguments: arguments, connectionID: connectionID, callID: callID)
    }

    private func asksFirst(_ tool: NamedTool) -> Bool {
        switch tool.descriptor.access {
        case .read: false
        case .write: entries[tool.connectionID]?.config.policies[tool.tool.name] != .allow
        case .destructive: true
        }
    }

    public func setPolicy(_ policy: ToolPolicy, for tool: String, of id: UUID) async throws {
        try await load()
        guard var config = entries[id]?.config else { return }
        config.policies[tool] = policy
        entries[id]?.config = config
        publish()
        try await repository.save(config)
    }

    // MARK: Widgets

    /// The widget for a result, or `nil` when it has nothing worth showing.
    public nonisolated func widget(for call: ToolCall, tool: ToolDescriptor, result: ToolResult) -> WidgetModel? {
        guard case .connection(let id, _) = tool.origin, let state = snapshot.withLock({ states in states.first { $0.id == id } }) else { return nil }
        var widget = WidgetMapper.widget(call: call, tool: tool, result: result, connection: state.config, tools: state.usableTools)
        widget?.account = accountLabel(of: id)
        return widget
    }

    /// Whose it is, while the service has more than one.
    private nonisolated func accountLabel(of id: UUID) -> String? {
        ServiceAccounts(snapshot.withLock { $0.map(\.config) }, catalog: ConnectionCatalog.entries).label(of: id)
    }

    /// The action with what its question brought. See `WidgetActing.prepare`.
    public nonisolated func completed(_ action: WidgetAction, with result: ToolResult) throws -> WidgetAction {
        try ActionReplies.completed(action, with: result, service: state(of: action).config.name)
    }

    /// The thing after an action, when the service told. Throws when it did not do it.
    public nonisolated func outcome(of action: WidgetAction, _ result: ToolResult) throws -> WidgetModel? {
        let state = try state(of: action)
        let tool = state.tools.first { $0.origin == .connection(id: action.connectionID, toolName: action.tool) }
        var widget = try ActionReplies.outcome(of: action, result, tool: tool, connection: state.config)
        widget?.account = accountLabel(of: action.connectionID)
        return widget
    }

    private nonisolated func state(of action: WidgetAction) throws -> ConnectionState {
        guard let state = snapshot.withLock({ states in states.first { $0.id == action.connectionID } }) else { throw WidgetActionError.unavailable }
        return state
    }
}
