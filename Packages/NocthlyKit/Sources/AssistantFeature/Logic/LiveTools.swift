import Foundation
import NocthlyCore
import Observation

/// What the connections can do right now, for what is offered on old results.
@Observable
final class LiveTools {
    private struct Connection: Equatable {
        /// The server's own names.
        var tools: Set<String>
        /// Whose it is, which a card tells before it does something.
        var name: String
        var account: String?
        /// Another one when it is somebody else's now.
        var toolKey: String?
    }

    private var connections: [UUID: Connection] = [:]

    /// - Returns: whether there is something else than before.
    func take(_ states: [ConnectionState]) -> Bool {
        let found = Dictionary(states.map { state in
            (state.id, Connection(tools: Set(state.usableTools.compactMap { tool in
                if case .connection(_, let name) = tool.origin { name } else { nil }
            }), name: state.config.name, account: state.config.account, toolKey: state.config.toolKey))
        }, uniquingKeysWith: { first, _ in first })
        guard connections != found else { return false }
        connections = found
        return true
    }

    /// Whether its connection has the tool, and is still of who it was when the action was drawn.
    func has(_ action: WidgetAction) -> Bool {
        guard let connection = connections[action.connectionID] else { return false }
        return connection.toolKey == action.toolKey && connection.tools.contains(action.tool)
    }
}
