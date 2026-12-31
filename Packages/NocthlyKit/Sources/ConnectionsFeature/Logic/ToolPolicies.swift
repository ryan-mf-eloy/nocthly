import Foundation
import NocthlyCore

/// The tools of a connection, in groups by what they can do, with what the person decided about each.
nonisolated enum ToolPolicies {
    struct Group: Identifiable, Equatable {
        var access: ToolAccess
        var tools: [ToolDescriptor]
        var id: ToolAccess { access }
    }

    /// The name the server uses, which is the key of `ConnectionConfig.policies`.
    static func key(_ tool: ToolDescriptor) -> String {
        if case .connection(_, let name) = tool.origin { name } else { tool.name }
    }

    /// By what the server says each one does, so a tool stays where it is when the person decides about it.
    static func groups(_ tools: [ToolDescriptor], matching search: String = "") -> [Group] {
        let words = search.split(separator: " ")
        let found = tools.filter { tool in
            words.allSatisfy { word in
                [tool.title, tool.description, key(tool)].contains { $0.localizedStandardContains(word) }
            }
        }
        let byAccess = Dictionary(grouping: found) { $0.declaredAccess ?? $0.access }
        return [ToolAccess.read, .write, .destructive].compactMap { access in
            guard let tools = byAccess[access], !tools.isEmpty else { return nil }
            return Group(access: access, tools: tools.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending })
        }
    }

    /// Something that destroys always asks.
    static func choices(for access: ToolAccess) -> [ToolPolicy] {
        access == .destructive ? [.ask, .block] : [.allow, .ask, .block]
    }

    /// What can be decided for a group at once. Tools that cannot have the choice stay as they are.
    static func choices(for group: Group) -> [ToolPolicy] {
        choices(for: group.access == .destructive || group.tools.allSatisfy { $0.access == .destructive } ? .destructive : group.access)
    }

    /// What all of them do, or `nil` when they differ.
    static func shared(_ tools: [ToolDescriptor], in config: ConnectionConfig) -> ToolPolicy? {
        let all = Set(tools.map { current($0, in: config) })
        return all.count == 1 ? all.first : nil
    }

    /// What most of them do. The others are the exceptions worth pointing out. In a tie, the more careful one.
    static func usual(_ tools: [ToolDescriptor], in config: ConnectionConfig) -> ToolPolicy {
        let counts = Dictionary(grouping: tools) { current($0, in: config) }.mapValues(\.count)
        let careful: [ToolPolicy] = [.block, .ask, .allow]
        return careful.max { counts[$0, default: 0] < counts[$1, default: 0] } ?? .ask
    }

    /// What happens when the tool is used.
    static func current(_ tool: ToolDescriptor, in config: ConnectionConfig) -> ToolPolicy {
        let saved = config.policies[key(tool)]
        if saved == .block { return .block }
        if tool.access == .destructive { return .ask }
        return saved ?? (tool.access == .read ? .allow : .ask)
    }

    /// Writes a decision. A choice the tool cannot have changes nothing.
    static func choose(_ policy: ToolPolicy, for tool: ToolDescriptor, in config: inout ConnectionConfig) {
        guard choices(for: tool.access).contains(policy) else { return }
        config.policies[key(tool)] = policy
    }

    /// The next choice in a direction, for the arrow keys.
    static func next(after policy: ToolPolicy, by step: Int, among choices: [ToolPolicy]) -> ToolPolicy {
        guard let index = choices.firstIndex(of: policy) else { return .ask }
        return choices[min(max(index + step, 0), choices.count - 1)]
    }
}
