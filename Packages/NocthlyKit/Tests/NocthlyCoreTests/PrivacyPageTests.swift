import Foundation
import NocthlyCore
import Testing

@Suite("Pages of System Settings")
struct PrivacyPageTests {
    @Test func aPageThatDoesNotOpenHasAnotherAddress() throws {
        let all = PrivacyPage.addresses("Privacy_Automation")
        #expect(all.count == 2)
        for page in all { #expect(PrivacyPage.alternatives(to: page) == all.filter { $0 != page }) }
    }

    @Test func otherLinksHaveNone() throws {
        for link in ["https://example.com/?Privacy_Automation", "x-apple.systempreferences:com.apple.Other?Privacy_Automation", "x-apple.systempreferences:"] {
            #expect(PrivacyPage.alternatives(to: try #require(URL(string: link))).isEmpty)
        }
    }
}
