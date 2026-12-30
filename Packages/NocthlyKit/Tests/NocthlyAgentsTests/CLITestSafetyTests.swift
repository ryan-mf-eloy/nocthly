import Testing
@testable import NocthlyAgents

@Suite("Test safety")
struct CLITestSafetyTests {
    @Test(arguments: ["claude", "codex", "agy"])
    func realAppsAreOutOfReach(name: String) async throws {
        let fake = try FakeCLI()
        #expect(await fake.runtime.locator.locate(name) == nil)
        try fake.install(name)
        #expect(await fake.runtime.locator.locate(name)?.path == fake.root.appending(path: "bin/\(name)").path)
    }
}
