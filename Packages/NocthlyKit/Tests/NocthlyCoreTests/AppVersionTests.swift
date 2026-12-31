import NocthlyCore
import Testing

struct AppVersionTests {
    @Test func ordersReleases() throws {
        let ordered = try ["0.1.0", "v0.2", "0.10.0", "1.0.0-beta.2", "1.0.0-beta.10", "1.0", "1.0.1"].map { try #require(AppVersion($0)) }
        for (earlier, later) in zip(ordered, ordered.dropFirst()) { #expect(earlier < later) }
    }

    @Test func missingNumbersAreZero() {
        #expect(AppVersion("1.0") == AppVersion("v1.0.0"))
        #expect(Set([AppVersion("1"), AppVersion("1.0.0")]).count == 1)
    }

    @Test(arguments: ["", "latest", "1..2", "1.x", "-1"]) func rejects(_ text: String) {
        #expect(AppVersion(text) == nil)
    }
}
