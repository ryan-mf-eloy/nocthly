import Foundation
import NocthlyCore
import Testing

/// The Keychain of a Mac, where each item only opens to the version of the app that wrote it.
private final class Keychain: Sendable {
    struct Item: Sendable {
        var text: String
        var owner: String
    }

    struct State: Sendable {
        var items: [String: Item] = [:]
        var reads = 0
        /// The windows that the person saw.
        var questions = 0
        var allows = true
        var failsToWrite = false
        /// As macOS does with what another version wrote.
        var keepsOthers = false
    }

    let state = MutexBox(State())
    /// Holds the answer of the person back.
    let gate = DispatchSemaphore(value: 0)
    let waits: Bool

    init(_ old: [String: String] = [:], owner: String = "1.0", waits: Bool = false) {
        self.waits = waits
        state.withLock { $0.items = old.mapValues { Item(text: $0, owner: owner) } }
    }

    func version(_ name: String) -> SecretVault { SecretVault(Drawer(keychain: self, version: name)) }
    var names: [String] { state.withLock { $0.items.keys.sorted() } }
    var questions: Int { state.withLock { $0.questions } }
}

private struct Failure: Error {}

private struct Drawer: SecretDrawer {
    let keychain: Keychain
    let version: String

    func names() -> [String] { keychain.names }

    func read(_ name: String, mayAsk: Bool) throws -> String? {
        let item = keychain.state.withLock { state in
            state.reads += 1
            return state.items[name]
        }
        guard let item else { return nil }
        if item.owner == version { return item.text }
        guard mayAsk else { throw SecretsClosed() }
        keychain.state.withLock { $0.questions += 1 }
        if keychain.waits { keychain.gate.wait() }
        guard keychain.state.withLock({ $0.allows }) else { throw SecretsClosed() }
        return item.text
    }

    func write(_ text: String, to name: String) throws {
        try keychain.state.withLock { state in
            guard !state.failsToWrite, state.items[name].map({ $0.owner == version }) ?? true else { throw Failure() }
            state.items[name] = Keychain.Item(text: text, owner: version)
        }
    }

    func remove(_ name: String) throws {
        try keychain.state.withLock { state in
            if state.keepsOthers, let item = state.items[name], item.owner != version { throw Failure() }
            state.items[name] = nil
        }
    }
}

struct SecretVaultTests {
    @Test func whatCannotBeRemovedDoesNotComeBack() throws {
        let keychain = Keychain()
        try keychain.version("1.0").setSecret("a", for: "key")
        keychain.state.withLock { $0.keepsOthers = true }
        let next = keychain.version("2.0")
        #expect(next.open())
        try next.setSecret(nil, for: "key")
        #expect(keychain.names == ["vault.1", "vault.2"])
        let again = keychain.version("2.0")
        #expect(try again.secret(for: "key") == nil)
        #expect(keychain.questions == 1)
    }

    @Test func manySecretsAreOneItemReadOnce() throws {
        let keychain = Keychain(), vault = keychain.version("1.0")
        for number in 1...5 { try vault.setSecret("\(number)", for: "key\(number)") }
        #expect(keychain.names == ["vault.1"])
        let again = keychain.version("1.0")
        keychain.state.withLock { $0.reads = 0 }
        for _ in 1...20 { #expect(try again.secret(for: "key3") == "3") }
        #expect(keychain.state.withLock { $0.reads } == 1)
        #expect(keychain.questions == 0)
    }

    @Test func theLastSecretTakesTheItemWithIt() throws {
        let keychain = Keychain(), vault = keychain.version("1.0")
        try vault.setSecret("a", for: "key")
        try vault.setSecret(nil, for: "key")
        #expect(keychain.names.isEmpty)
        #expect(try vault.secret(for: "key") == nil)
    }

    /// "Allow" is good for one reading only, and the app must not need another.
    @Test func aNewVersionAsksOnceAndNeverAgain() throws {
        let keychain = Keychain()
        try keychain.version("1.0").setSecret("a", for: "key")
        let new = keychain.version("2.0")
        #expect(throws: SecretsClosed.self) { try new.secret(for: "key") }
        #expect(keychain.questions == 0)
        #expect(new.open())
        #expect(try new.secret(for: "key") == "a")
        #expect(keychain.names == ["vault.2"])
        #expect(new.open())
        let next = keychain.version("2.0")
        #expect(try next.secret(for: "key") == "a")
        #expect(keychain.questions == 1)
    }

    @Test func aNoIsNotAskedAgainByItselfAndLosesNothing() throws {
        let keychain = Keychain()
        try keychain.version("1.0").setSecret("a", for: "key")
        keychain.state.withLock { $0.allows = false }
        let new = keychain.version("2.0")
        #expect(!new.open())
        #expect(throws: SecretsClosed.self) { try new.secret(for: "key") }
        // Writing now would put an almost empty vault in the place of the full one.
        #expect(throws: SecretsClosed.self) { try new.setSecret("b", for: "other") }
        #expect(keychain.questions == 1)
        #expect(keychain.names == ["vault.1"])
        keychain.state.withLock { $0.allows = true }
        #expect(new.open())
        #expect(try new.secret(for: "key") == "a")
    }

    @Test func thereIsOneWindowHoweverManyAsk() async throws {
        let keychain = Keychain(waits: true)
        try keychain.version("1.0").setSecret("a", for: "key")
        let new = keychain.version("2.0")
        let first = Task.detached { new.open() }
        while keychain.questions == 0 { try await Task.sleep(for: .milliseconds(2)) }
        // Nobody waits behind the window either.
        #expect(!new.open())
        #expect(throws: SecretsClosed.self) { try new.secret(for: "key") }
        keychain.gate.signal()
        #expect(await first.value)
        #expect(keychain.questions == 1)
    }

    @Test func theItemsOfBeforeAreTakenInWhenTheMacGivesThem() throws {
        let keychain = Keychain(["openAI": "a", "gemini": "b"]), vault = keychain.version("1.0")
        #expect(try vault.secret(for: "openAI") == "a")
        #expect(keychain.names == ["vault.1"])
        #expect(try keychain.version("1.0").secret(for: "gemini") == "b")
    }

    /// One window for each was the problem.
    @Test func theItemsOfBeforeThatNeedAWindowAreLeftAlone() throws {
        let keychain = Keychain(["openAI": "a", "gemini": "b"]), vault = keychain.version("2.0")
        #expect(try vault.secret(for: "openAI") == nil)
        #expect(keychain.names == ["gemini", "openAI"])
        try vault.setSecret("new", for: "openAI")
        #expect(keychain.names == ["gemini", "vault.1"])
        // Removing one that the app cannot read also removes it from the Mac.
        let again = keychain.version("2.0")
        try again.setSecret(nil, for: "gemini")
        #expect(keychain.names == ["vault.1"])
        #expect(try again.secret(for: "openAI") == "new")
        #expect(keychain.questions == 0)
    }

    @Test func nothingIsLostWhenTheKeychainDoesNotWrite() throws {
        let keychain = Keychain()
        try keychain.version("1.0").setSecret("a", for: "key")
        let new = keychain.version("2.0")
        keychain.state.withLock { $0.failsToWrite = true }
        #expect(new.open())
        #expect(try new.secret(for: "key") == "a")
        #expect(throws: Failure.self) { try new.setSecret("b", for: "key") }
        #expect(try new.secret(for: "key") == "a")
        #expect(keychain.names == ["vault.1"])
    }

    @MainActor @Test func theDeskSaysWhenItOpens() async throws {
        let keychain = Keychain()
        try keychain.version("1.0").setSecret("a", for: "key")
        let desk = SecretsDesk(keychain.version("2.0"))
        var openings = 0
        desk.onOpen = { openings += 1 }
        let following = Task { await desk.follow() }
        defer { following.cancel() }
        while !desk.isClosed { try await Task.sleep(for: .milliseconds(2)) }
        #expect(keychain.questions == 0)
        await desk.open()
        while desk.isClosed { try await Task.sleep(for: .milliseconds(2)) }
        #expect(openings == 1)
    }
}
