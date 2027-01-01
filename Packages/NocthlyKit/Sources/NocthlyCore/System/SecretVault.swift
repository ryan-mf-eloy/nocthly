import Foundation
import Observation

/// Where a vault keeps its texts, each under a name. In the app, the login keychain of the person.
public protocol SecretDrawer: Sendable {
    /// Everything that is there. Only names, so the Mac has nothing to ask.
    func names() throws -> [String]
    /// - Parameter mayAsk: the Mac may show its window and wait for the person. Without it, throws `SecretsClosed` instead.
    /// - Returns: `nil` when there is nothing with this name.
    func read(_ name: String, mayAsk: Bool) throws -> String?
    /// Never asks.
    func write(_ text: String, to name: String) throws
    /// Never asks. It is fine when there is nothing with this name.
    func remove(_ name: String) throws
}

/// The Mac only gives the secrets after asking the person, and nobody asked them yet.
public struct SecretsClosed: LocalizedError {
    public init() {}
    public var errorDescription: String? {
        L("As Chaves do Mac estão fechadas para o Nocthly.", "The Mac's Keychain is closed to Nocthly.")
    }
}

/// Every secret in one item of the drawer, read once and kept in memory while the app is open.
///
/// The Mac takes each version of an app that Apple did not sign for another app, and asks the person before it gives this
/// one what the last one kept. It asks for each item and each time it is read, so here there is one item and one reading.
/// The question only comes from `open()`. Everything else fails with `SecretsClosed` until then.
public final class SecretVault: SecretStore {
    private struct State {
        /// `nil` until they could be read.
        var values: [String: String]?
        /// The item they are in.
        var item: String?
        /// Items of before there was a vault, one for each secret, that the Mac does not give without asking.
        var leftovers: Set<String> = []
        var isClosed = false
        var isAsking = false
        var announced = false
    }

    private static let prefix = "vault."

    private let drawer: any SecretDrawer
    private let state = MutexBox(State())
    private let broadcaster = ChangeBroadcaster<Bool>()

    public init(_ drawer: any SecretDrawer) { self.drawer = drawer }

    // MARK: SecretStore

    public func secret(for key: String) throws -> String? {
        defer { announce() }
        return try state.withLock { try loaded(&$0)[key] }
    }

    public func setSecret(_ value: String?, for key: String) throws {
        defer { announce() }
        try state.withLock { state in
            var values = try loaded(&state)
            if values[key] != value {
                values[key] = value
                try keep(values, in: &state)
            }
            // Another one took its place, or it is not wanted any more.
            if state.leftovers.remove(key) != nil { try? drawer.remove(key) }
        }
    }

    // MARK: Opening

    /// Whether the Mac has to ask the person first. The current answer, then each change.
    public func closings() -> AsyncStream<Bool> { broadcaster.stream(startingWith: state.withLock { $0.isClosed }) }

    /// Reads what there is, without asking.
    public func prepare() {
        _ = try? state.withLock { _ = try loaded(&$0) }
        announce()
    }

    /// Lets the Mac ask, and waits for the answer. Never call it on the main thread.
    /// - Returns: whether the secrets are here now.
    @discardableResult
    public func open() -> Bool {
        prepare()
        // The lock is not held while the person thinks: whoever needs a secret meanwhile hears that it is closed.
        let mayAsk = state.withLock { state in
            guard state.isClosed, !state.isAsking else { return false }
            state.isAsking = true
            return true
        }
        guard mayAsk else { return state.withLock { $0.values != nil } }
        let found = Result { try newest(of: try drawer.names(), mayAsk: true) }
        defer { announce() }
        return state.withLock { state in
            state.isAsking = false
            guard case .success(let found) = found else { return false }
            state.isClosed = false
            state.values = found?.values ?? [:]
            state.item = found?.item
            moveIn(&state)
            return true
        }
    }

    private func announce() {
        let hasChanged = state.withLock { state in
            defer { state.announced = state.isClosed }
            return state.announced != state.isClosed
        }
        if hasChanged { broadcaster.send(state.withLock { $0.isClosed }) }
    }

    private func loaded(_ state: inout State) throws -> [String: String] {
        if let values = state.values { return values }
        guard !state.isClosed else { throw SecretsClosed() }
        do {
            let names = try drawer.names()
            let others = Set(names.filter { Self.number(of: $0) == nil })
            if let found = try newest(of: names, mayAsk: false) {
                state.values = found.values
                state.item = found.item
                state.leftovers = others
            } else {
                try takeOver(others, in: &state)
            }
            return state.values ?? [:]
        } catch let error as SecretsClosed {
            state.isClosed = true
            throw error
        }
    }

    /// The last vault that was written. An older one is only there when the app was closed between writing one and
    /// removing the other.
    private func newest(of names: [String], mayAsk: Bool) throws -> (item: String, values: [String: String])? {
        let items = names.filter { Self.number(of: $0) != nil }.sorted { Self.number(of: $0) ?? 0 > Self.number(of: $1) ?? 0 }
        for item in items {
            guard let text = try drawer.read(item, mayAsk: mayAsk) else { continue }
            if let values = try? JSONDecoder().decode([String: String].self, from: Data(text.utf8)) { return (item, values) }
        }
        return nil
    }

    /// Before there was a vault, each secret had an item. Asking for each of them is what the vault is here to end, so what
    /// the Mac does not give at once stays where it is, and the person signs in again.
    private func takeOver(_ names: Set<String>, in state: inout State) throws {
        var values: [String: String] = [:]
        for name in names {
            do { values[name] = try drawer.read(name, mayAsk: false) } catch is SecretsClosed { state.leftovers.insert(name) }
        }
        state.values = values
        guard !values.isEmpty, (try? keep(values, in: &state)) != nil else { return }
        for name in values.keys { try? drawer.remove(name) }
    }

    /// The item belongs to the version that wrote it. A new one, of this version, is what makes the question come only once,
    /// even for whoever did not choose "Always Allow". The old one only goes when the new one is there.
    private func moveIn(_ state: inout State) {
        let names = (try? drawer.names()) ?? []
        state.leftovers = Set(names.filter { Self.number(of: $0) == nil })
        guard let old = state.item, let values = state.values else { return }
        state.item = nil
        do { try keep(values, in: &state) } catch { return state.item = old }
        for name in names where Self.number(of: name) != nil && name != state.item { try? drawer.remove(name) }
    }

    private func keep(_ values: [String: String], in state: inout State) throws {
        // One of another version that could not be removed would be found in its place.
        let isAlone = try state.item.map { item in try !drawer.names().contains { Self.number(of: $0) != nil && $0 != item } } ?? true
        if values.isEmpty, isAlone {
            if let item = state.item { try drawer.remove(item) }
            state.item = nil
        } else {
            let item = try state.item ?? Self.prefix + String(1 + (drawer.names().compactMap(Self.number).max() ?? 0))
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            try drawer.write(String(decoding: try encoder.encode(values), as: UTF8.self), to: item)
            state.item = item
        }
        state.values = values
    }

    private static func number(of name: String) -> Int? {
        name.hasPrefix(prefix) ? Int(name.dropFirst(prefix.count)) : nil
    }
}

/// What the screens know of the vault, and the button that opens it.
@MainActor
@Observable
public final class SecretsDesk {
    /// The Mac will ask the person before it gives the secrets.
    public private(set) var isClosed = false
    /// The window of the Mac is there, waiting.
    public private(set) var isAsking = false
    /// The secrets are here after having been closed: what failed without them can try again.
    @ObservationIgnored public var onOpen: () -> Void = {}

    @ObservationIgnored private let vault: SecretVault

    /// - Parameter isClosed: what is known before `follow` starts.
    public nonisolated init(_ vault: SecretVault, isClosed: Bool = false) {
        self.vault = vault
        _isClosed = isClosed
    }

    /// Runs until it is cancelled.
    public func follow() async {
        await Self.prepare(vault)
        for await isClosed in vault.closings() {
            let hasOpened = self.isClosed && !isClosed
            if self.isClosed != isClosed { self.isClosed = isClosed }
            if hasOpened { onOpen() }
        }
    }

    public func open() async {
        guard !isAsking else { return }
        isAsking = true
        await Self.open(vault)
        isAsking = false
    }

    @concurrent
    private nonisolated static func prepare(_ vault: SecretVault) async { vault.prepare() }

    /// The Mac holds the thread until the person answers, so it gets one of its own.
    private nonisolated static func open(_ vault: SecretVault) async {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                vault.open()
                continuation.resume()
            }
        }
    }
}
