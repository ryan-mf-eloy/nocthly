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

    /// The group of a tool.
    ///
    /// The access that arrives here already has the person's decision in it: an allowed tool looks like one that only
    /// reads. What the server said about it is no longer known, so it is shown among those that make changes, which
    /// is never too optimistic.
    static func access(of tool: ToolDescriptor, in config: ConnectionConfig) -> ToolAccess {
        tool.access == .read && config.policies[key(tool)] == .allow ? .write : tool.access
    }

    /// - Parameter known: groups seen earlier in this visit, so a tool does not jump when its policy changes.
    static func groups(
        _ tools: [ToolDescriptor], in config: ConnectionConfig, known: [String: ToolAccess] = [:], matching search: String = ""
    ) -> [Group] {
        let words = search.split(separator: " ")
        let found = tools.filter { tool in
            words.allSatisfy { word in
                [tool.title, tool.description, key(tool)].contains { $0.localizedStandardContains(word) }
            }
        }
        let byAccess = Dictionary(grouping: found) { known[key($0)] ?? access(of: $0, in: config) }
        return [ToolAccess.read, .write, .destructive].compactMap { access in
            guard let tools = byAccess[access], !tools.isEmpty else { return nil }
            return Group(access: access, tools: tools.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending })
        }
    }

    /// Something that destroys always asks.
    static func choices(for access: ToolAccess) -> [ToolPolicy] {
        access == .destructive ? [.ask, .block] : [.ask, .allow, .block]
    }

    /// What happens when the tool is used, counting what was allowed for good in a conversation.
    static func current(_ tool: ToolDescriptor, in config: ConnectionConfig, alwaysAllowed: [String]) -> ToolPolicy {
        let saved = config.policies[key(tool)]
        if saved == .block { return .block }
        if tool.access == .destructive { return .ask }
        if saved == .allow || alwaysAllowed.contains(tool.name) { return .allow }
        if saved == .ask { return .ask }
        return tool.access == .read ? .allow : .ask
    }

    /// Writes a decision. A choice the tool cannot have changes nothing.
    ///
    /// - Parameter alwaysAllowed: loses the tool unless it is being allowed; otherwise it would go on without asking.
    static func choose(
        _ policy: ToolPolicy, for tool: ToolDescriptor, in config: inout ConnectionConfig, alwaysAllowed: inout [String]
    ) {
        guard choices(for: tool.access).contains(policy) else { return }
        config.policies[key(tool)] = policy
        if policy != .allow { alwaysAllowed.removeAll { $0 == tool.name } }
    }

    /// The next choice in a direction, for the arrow keys.
    static func next(after policy: ToolPolicy, by step: Int, for access: ToolAccess) -> ToolPolicy {
        let choices = choices(for: access)
        guard let index = choices.firstIndex(of: policy) else { return .ask }
        return choices[min(max(index + step, 0), choices.count - 1)]
    }
}
