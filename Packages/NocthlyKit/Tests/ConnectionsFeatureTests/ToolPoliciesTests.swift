import Foundation
import NocthlyCore
import Testing

@testable import ConnectionsFeature

@Suite struct ToolPoliciesTests {
    private let config = SampleStates.files.config
    private let tools = SampleStates.files.tools

    private func tool(_ key: String) throws -> ToolDescriptor {
        try #require(tools.first { ToolPolicies.key($0) == key })
    }

    @Test func groupsByWhatAToolCanDo() {
        let state = SampleStates.notion
        let groups = ToolPolicies.groups(state.tools)
        #expect(groups.map(\.access) == [.read, .write, .destructive])
        #expect(groups.map(\.tools.count) == [3, 5, 1])
    }

    @Test func searchesNamesAndDescriptions() {
        let state = SampleStates.notion
        #expect(ToolPolicies.groups(state.tools, matching: "delete pages").flatMap(\.tools).count == 1)
        #expect(ToolPolicies.groups(state.tools, matching: "zzz").isEmpty)
    }

    @Test func aToolStaysWhereItsServerPutsItWhateverThePersonDecides() throws {
        // Asking before a tool that only reads treats it as one that writes.
        var asked = try tool("read_file")
        (asked.access, asked.declaredAccess) = (.write, .read)
        #expect(ToolPolicies.groups([asked]).map(\.access) == [.read])
    }

    @Test func whatDestroysCanNeverBeAllowed() throws {
        let delete = try tool("delete_file")
        #expect(ToolPolicies.choices(for: .destructive) == [.ask, .block])
        var changed = config
        ToolPolicies.choose(.allow, for: delete, in: &changed)
        #expect(changed == config)

        changed.policies["delete_file"] = .allow
        #expect(ToolPolicies.current(delete, in: changed) == .ask)
        #expect(ToolPolicies.next(after: .ask, by: -1, among: ToolPolicies.choices(for: .destructive)) == .ask)
        #expect(ToolPolicies.next(after: .ask, by: 1, among: ToolPolicies.choices(for: .destructive)) == .block)
        let group = ToolPolicies.Group(access: .write, tools: [delete])
        #expect(ToolPolicies.choices(for: group) == [.ask, .block])
    }

    @Test func whatMostToolsDoIsTheRule() throws {
        let writes = [try tool("write_file"), try tool("move_file")]
        // One asks and the other is blocked.
        #expect(ToolPolicies.shared(writes, in: config) == nil)
        #expect(ToolPolicies.usual(writes, in: config) == .block)
        #expect(ToolPolicies.usual(writes + [try tool("delete_file")], in: config) == .ask)
        #expect(ToolPolicies.shared([], in: config) == nil)
    }

    @Test func tellsWhatHappensToEachTool() throws {
        let write = try tool("write_file")
        #expect(ToolPolicies.current(write, in: config) == .ask)
        #expect(ToolPolicies.current(try tool("read_file"), in: config) == .allow)
        #expect(ToolPolicies.current(try tool("move_file"), in: config) == .block)
        var changed = config
        ToolPolicies.choose(.allow, for: write, in: &changed)
        #expect(ToolPolicies.current(write, in: changed) == .allow)
        ToolPolicies.choose(.ask, for: write, in: &changed)
        #expect(ToolPolicies.current(write, in: changed) == .ask)
    }
}

@Suite struct CursorMapTests {
    /// Two rows of a list, then a grid of 3 columns with 5 cards.
    private let map = CursorMap([.init(items: [1, 2]), .init(items: [10, 11, 12, 13, 14], columns: 3), .init(items: [])])

    @Test func startsAtTheNearestEnd() {
        #expect(map.next(from: nil, .down) == 1)
        #expect(map.next(from: nil, .up) == 14)
        #expect(map.next(from: 99, .down) == 1)
        #expect(CursorMap<Int>([]).next(from: nil, .down) == nil)
    }

    @Test(arguments: [
        (1, CursorMap<Int>.Direction.down, 2), (2, .down, 10), (10, .up, 2), (10, .right, 11), (12, .right, 12), (10, .left, 10),
        (11, .down, 14), (12, .down, 14), (13, .up, 10), (14, .down, 14), (1, .up, 1), (14, .right, 14),
    ])
    func moves(_ from: Int, _ direction: CursorMap<Int>.Direction, _ to: Int) {
        #expect(map.next(from: from, direction) == to)
    }

    @Test func goesUpIntoTheLastRowOfAGrid() {
        let map = CursorMap([.init(items: [1, 2, 3, 4], columns: 3), .init(items: [9])])
        #expect(map.next(from: 9, .up) == 4)
    }
}
