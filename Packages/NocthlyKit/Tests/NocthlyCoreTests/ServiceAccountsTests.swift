import Foundation
import NocthlyCore
import Testing

struct ServiceAccountsTests {
    private let gmail = CatalogEntry(
        id: "gmail", name: "Gmail", summary: BilingualText("", ""), transport: .http(url: URL(string: "https://gmail.test/mcp")!),
        auth: .oauth, signIn: .oneClick, helpURL: URL(string: "https://gmail.test")!, symbol: "envelope"
    )

    private func connection(_ name: String, _ account: String? = nil) -> ConnectionConfig {
        ConnectionConfig(name: name, catalogID: "gmail", account: account, transport: gmail.transport)
    }

    @Test func oneAccountNeedsNoName() {
        let only = connection("Gmail", "ana@acme.test")
        var borrowed = connection("Gmail", "bia@acme.test")
        borrowed.transport = .http(url: URL(string: "https://elsewhere.test/mcp")!)
        let accounts = ServiceAccounts([only, borrowed], catalog: [gmail])
        #expect(accounts.label(of: only.id) == nil && accounts.label(of: borrowed.id) == nil && accounts.label(of: nil) == nil)
        #expect(accounts.service(of: only) == "Gmail")
    }

    @Test func theNameOfThePersonComesBeforeTheAddress() {
        let ana = connection("Gmail", "ana@acme.test"), work = connection("Trabalho", "bia@acme.test"), silent = connection("Gmail 3")
        let accounts = ServiceAccounts([ana, work, silent], catalog: [gmail])
        #expect([ana, work, silent].map { accounts.label(of: $0.id) } == ["ana@acme.test", "Trabalho", "Gmail 3"])
        #expect([ana, work, silent].map { accounts.description(of: $0.id) } == ["ana@acme.test", "Trabalho (bia@acme.test)", "Gmail 3"])
        #expect([ana, work, silent].map(accounts.service) == ["Gmail", "Gmail", "Gmail"])
        #expect(accounts.fullName(of: work) == "Gmail · Trabalho" && ServiceAccounts([work], catalog: [gmail]).fullName(of: work) == "Trabalho")
    }

    @Test func twoOfTheSamePersonAreToldApart() {
        let one = connection("Gmail", "ana"), two = connection("Gmail 2", "ana")
        let accounts = ServiceAccounts([one, two], catalog: [gmail])
        #expect([one, two].map { accounts.label(of: $0.id) } == ["ana · Gmail", "ana · Gmail 2"])
        #expect(accounts.description(of: two.id) == "ana · Gmail 2")
    }

    @Test(arguments: [("Gmail", true), ("Gmail 2", true), ("Gmail 12", true), ("Gmail ", false), ("Gmail da Ana", false), ("Gmail2", false), ("Casa", false)])
    func knowsWhichNamesNobodyChose(name: String, isAutomatic: Bool) {
        #expect(ServiceAccounts.isAutomatic(name, service: "Gmail") == isAutomatic)
    }
}
