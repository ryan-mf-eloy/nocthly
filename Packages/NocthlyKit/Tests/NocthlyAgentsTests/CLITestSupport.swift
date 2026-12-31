import Foundation
import Testing
import NocthlyCore
@testable import NocthlyAgents

/// A temporary folder with fake command-line apps that replay transcripts.
///
/// The search path holds that folder and nothing else. The machine running the tests may well have the real apps,
/// signed in, and a test must never be able to start one.
final class FakeCLI: Sendable {
    let root: URL
    let runtime: CLIRuntime

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "nocthly-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appending(path: "bin"), withIntermediateDirectories: true)
        let environment = [
            "HOME": root.path, "PATH": root.appending(path: "bin").path,
            "ANTHROPIC_API_KEY": "sk-should-never-be-seen", "OPENAI_API_KEY": "sk-should-never-be-seen",
            "GEMINI_API_KEY": "sk-should-never-be-seen",
        ]
        runtime = CLIRuntime(
            folder: root.appending(path: "app"),
            locator: CLILocator(configuration: .init(
                shell: nil, environment: environment, knownFolders: [root.appending(path: "bin")]
            ))
        )
    }

    deinit {
        runtime.killAll()
        try? FileManager.default.removeItem(at: root)
    }

    /// By full path, because the fake's own search path does not lead to it.
    private static let python = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":")
        .map { "\($0)/python3" }.first(where: FileManager.default.isExecutableFile)

    static func fixture(_ name: String) throws -> String {
        let url = Bundle.module.resourceURL?.appending(path: "Fixtures/cli/\(name)")
        return try String(contentsOf: #require(url), encoding: .utf8)
    }

    /// Installs a fake app whose runs replay `transcripts`, each made of one or more fixture files.
    func install(
        _ name: String, version: String = "2.1.358 (Fake)", status: String? = nil, transcripts: [[String]] = []
    ) throws {
        let bin = root.appending(path: "bin")
        let script = try Self.fixture("fake-cli.py").split(separator: "\n", maxSplits: 1)[1]
        try writeExecutable("#!\(#require(Self.python))\n\(script)", to: bin.appending(path: name))
        try "< \(version)\n".write(to: bin.appending(path: "\(name).version"), atomically: true, encoding: .utf8)
        if let status {
            try status.write(to: bin.appending(path: "\(name).status"), atomically: true, encoding: .utf8)
        }
        for (index, files) in transcripts.enumerated() {
            try files.map(Self.fixture).joined(separator: "\n")
                .write(to: bin.appending(path: "\(name).\(index + 1)"), atomically: true, encoding: .utf8)
        }
    }

    /// Everything a run recorded under `entry`: its "arguments", "environment", "input" lines, "signal"...
    func recorded(_ entry: String, _ name: String, run: String = "1") throws -> [JSONValue] {
        let log = try String(contentsOf: root.appending(path: "bin/\(name).\(run).log"), encoding: .utf8)
        return try log.split(separator: "\n").compactMap { try JSONValue(parsing: String($0))[entry] }
    }

    var leftoverFiles: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: root.appending(path: "app/run").path)) ?? []
    }

    static let bridge = BridgeCommand(path: "/Applications/Nocthly.app/bridge", environment: [
        BridgeListener.socketVariable: "/tmp/bridge.sock", BridgeListener.tokenVariable: "test-token-123",
    ])
    static let searchNotes = ToolDescriptor(
        name: "search_notes", title: "Search notes", description: "Finds notes", inputSchema: ["type": "object"],
        access: .read
    )

    static func request(
        _ text: String = "When is the launch?", session: String? = nil, model: String = ""
    ) -> AgentRequest {
        AgentRequest(
            model: model, system: "Be brief.", messages: [.user(text)], tools: [searchNotes], sessionID: session
        )
    }
}

/// Linux refuses to run a file that is open for writing, even in a child another test has just forked. Holding the
/// lock that processes start under keeps that from happening.
func writeExecutable(_ content: String, to url: URL) throws {
    try CLISystem.descriptors.withLock { _ in
        try content.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }
}

func collect(_ stream: AsyncThrowingStream<AgentEvent, any Error>) async throws -> [AgentEvent] {
    var events: [AgentEvent] = []
    for try await event in stream { events.append(event) }
    return events
}

extension [AgentEvent] {
    var text: String {
        compactMap { if case .textDelta(let text) = $0 { text } else { nil } }.joined()
    }
}

/// Checks `condition` until it holds, for at most `limit`.
func eventually(within limit: Duration = .seconds(40), _ condition: () async throws -> Bool) async throws -> Bool {
    let deadline = ContinuousClock.now + limit
    while ContinuousClock.now < deadline {
        if try await condition() { return true }
        try await Task.sleep(for: .milliseconds(10))
    }
    return try await condition()
}
