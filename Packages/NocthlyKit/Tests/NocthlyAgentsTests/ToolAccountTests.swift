import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAgents

/// What a model hears about whose tools it has.
struct ToolAccountTests {
    private let gmail = CatalogEntry(
        id: "gmail", name: "Gmail", summary: BilingualText("", ""), transport: .http(url: URL(string: "https://gmail.test/mcp")!),
        auth: .oauth, signIn: .oneClick, helpURL: URL(string: "https://gmail.test")!, symbol: "envelope"
    )

    private func account(_ address: String, _ name: String = "Gmail") -> ConnectionConfig {
        ConnectionConfig(name: name, catalogID: "gmail", account: address, transport: gmail.transport)
    }

    private func tools(_ config: ConnectionConfig, _ key: String, _ names: [String] = ["search", "send"]) -> [ToolDescriptor] {
        names.map {
            ToolDescriptor(
                name: "\(key)_\($0)", title: $0, description: "Does \($0) in the mail.", inputSchema: ["type": "object"],
                access: $0 == "send" ? .write : .read, origin: .connection(id: config.id, toolName: $0)
            )
        }
    }

    private func hub(_ lists: [ToolDescriptor], _ configs: [ConnectionConfig], approvals: ScriptedApprovals = ScriptedApprovals()) -> ToolHub {
        ToolHub(ScriptedTools([]), connections: ScriptedTools(lists, configs: configs, entries: [gmail]), approvals: approvals)
    }

    private func find(_ query: String, _ hub: ToolHub, in scope: ToolScope = ToolScope()) async throws -> JSONValue {
        try JSONValue(parsing: Data(await hub.run(ToolCall(id: "1", name: "find_tools", arguments: ["query": .string(query)]), in: scope).text.utf8))
    }

    @Test func aToolSaysWhoseItIsOnlyWhenThereIsAChoice() async {
        let ana = account("ana@acme.test"), bia = account("bia@acme.test", "Trabalho")
        let alone = await hub(tools(ana, "gmail"), [ana]).tools()
        #expect(alone.map(\.description) == ["Does search in the mail.", "Does send in the mail."])
        let both = await hub(tools(ana, "gmail") + tools(bia, "gmail-2"), [ana, bia]).tools()
        #expect(both.map(\.description) == [
            "For the account Trabalho (bia@acme.test). Does search in the mail.", "For the account Trabalho (bia@acme.test). Does send in the mail.",
            "For the account ana@acme.test. Does search in the mail.", "For the account ana@acme.test. Does send in the mail.",
        ])
        // In a project with one of them there is nothing to choose, and nothing to tell about the other.
        let scope = ToolScope(project: ToolProject(id: UUID(), connections: [ana.id]))
        let reached = await hub(tools(ana, "gmail") + tools(bia, "gmail-2"), [ana, bia]).tools(in: scope)
        #expect(reached.map(\.description) == ["Does search in the mail.", "Does send in the mail."])
    }

    @Test func theAccountsOfAServiceDoNotFillTheAnswer() async throws {
        let configs = (1...6).map { account("person\($0)@acme.test", $0 == 1 ? "Gmail" : "Gmail \($0)") }
        let names = ["archive", "label", "move", "mute", "print", "search", "send", "snooze", "star"]
        let hub = hub(configs.enumerated().flatMap { tools($1, $0 == 0 ? "gmail" : "gmail-\($0 + 1)", names) }, configs)
        #expect(await hub.tools().map(\.name) == ["find_tools", "use_tool"])

        let found = try #require(try await find("mail", hub).arrayValue)
        #expect(found.count == 8)
        #expect(found.allSatisfy { $0["names"]?.arrayValue?.count == 6 && $0["name"] == nil })
        #expect(found[0]["description"] == "Does archive in the mail.")

        // The account the person named comes first.
        let named = try await find("star person4", hub)[0]?["names"]?[0]
        #expect(named == ["account": "person4@acme.test", "name": "gmail-4_star"])

        let none = await hub.run(ToolCall(id: "1", name: "find_tools", arguments: ["query": "zzz"]), in: ToolScope()).text
        #expect(none.contains("Gmail (person1@acme.test, person2@acme.test"))
    }

    @Test func anApprovalSaysWhichAccount() async {
        let ana = account("ana@acme.test"), bia = account("bia@acme.test", "Trabalho")
        let approvals = ScriptedApprovals()
        _ = await hub(tools(bia, "gmail"), [bia], approvals: approvals).run(ToolCall(id: "1", name: "gmail_send", arguments: [:]), in: ToolScope())
        _ = await hub(tools(ana, "gmail") + tools(bia, "gmail-2"), [ana, bia], approvals: approvals)
            .run(ToolCall(id: "2", name: "gmail-2_send", arguments: [:]), in: ToolScope())
        #expect(approvals.requests.map(\.destination) == ["Trabalho", "Gmail"])
        #expect(approvals.requests.map(\.account) == [nil, "Trabalho"])
    }
}
