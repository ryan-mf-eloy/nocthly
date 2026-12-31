import NocthlyCore
import SwiftUI

/// What an action will look like once it is done, drawn like the service draws it: the message in its channel, the
/// event in the day, the issue with its state. For approvals.
public struct ActionPreview: View {
    /// Arguments that the drawing does not show. Whoever uses it lists them: the person decides from what they see.
    public let missingKeys: [String]

    /// - Parameters:
    ///   - toolName: as the service names it, e.g. "chat_postMessage".
    ///   - arguments: what the assistant wants to send.
    /// - Returns: `nil` when the action has no drawing of its own.
    public init?(serviceID: String?, serviceName: String, toolName: String, arguments: JSONValue) {
        return nil
    }

    public var body: some View { EmptyView() }
}
