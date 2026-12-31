import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Interactive apps that services send with their answers (MCP Apps), drawn inside the panel.
public enum AppViews {
    /// What the app shell puts in the environment value `widgetAppView`, once for every screen.
    ///
    /// - Parameter maximumHeight: an app that wants to be taller scrolls inside.
    public static func widgetAppView(
        services: AppServices, notch: NotchModel, maximumHeight: CGFloat = 420
    ) -> @MainActor (WidgetModel) -> AnyView {
        { widget in
            guard case .app(let connection, let address, let input, let result) = widget.content else { return AnyView(EmptyView()) }
            let surroundings = AppSurroundings(
                resource: { try await services.connections.appResource(uri: address, connectionID: connection) },
                tool: {
                    let state = await services.connections.currentStates().first { $0.id == connection }
                    return state?.tools.first { $0.appResourceURI == address }
                },
                callTool: { try await services.connections.callFromApp(tool: $0, arguments: $1, connectionID: connection) },
                open: { services.system.open($0) },
                ask: { services.handoff.ask($0, in: notch) },
                makePage: { WebAppPage() },
                maximumHeight: maximumHeight
            )
            return AnyView(AppWidgetView(serviceName: widget.serviceName, session: AppSession(
                input: input, result: result, surroundings: surroundings
            )))
        }
    }
}
