import Foundation
import NocthlyCore
import Observation

/// What the connections can do right now, for what is offered on old results.
@Observable
final class LiveTools {
    /// By connection, the server's own names.
    private var names: [UUID: Set<String>] = [:]

    func take(_ states: [ConnectionState]) {
        let found = Dictionary(states.map { state in
            (state.id, Set(state.usableTools.compactMap { tool in
                if case .connection(_, let name) = tool.origin { name } else { nil }
            }))
        }, uniquingKeysWith: { first, _ in first })
        if names != found { names = found }
    }

    func has(_ tool: String, of connection: UUID) -> Bool { names[connection]?.contains(tool) == true }
}
