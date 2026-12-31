import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The states of an app that are not its page, which only a real web view can draw.
public enum AppViewScenes {
    private static let size = CGSize(width: NotchLayout.panelWidth, height: 116)

    public static func all() -> [SnapshotScene] {
        [
            scene("loading", .loading),
            scene("failed", .failed(L("O serviço não respondeu a tempo.", "The service took too long to answer."))),
            scene("stopped", .failed(nil)),
            scene("stuck", .stuck),
            scene("closed", .closed),
            question("question-link", .link(URL(string: "https://www.notion.so/nocthly/plano-de-lancamento-2c81")!)),
            question("question-message", .message(L(
                "Marque as três tarefas atrasadas como feitas e avise o time.",
                "Mark the three late tasks as done and tell the team."
            ))),
        ]
    }

    private static func scene(_ name: String, _ stage: AppSession.Stage) -> SnapshotScene {
        SnapshotScene("app-view-\(name)", size: size) {
            WidgetView(widget: widget) { _ in }
                .environment(\.widgetAppView) { _ in AnyView(AppStageView(stage: stage) {}) }
                .padding(NTheme.Space.inset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .nocthlyEnvironment()
        }
    }

    private static var widget: WidgetModel {
        WidgetModel(
            title: L("Quadro da semana", "Board of the week"), serviceName: "Notion", serviceID: "notion",
            content: .app(connectionID: UUID(), resourceURI: "ui://notion/board", input: .null, result: ToolResult(callID: "1", content: []))
        )
    }

    private static func question(_ name: String, _ question: AppSession.Question) -> SnapshotScene {
        SnapshotScene("app-view-\(name)", size: CGSize(width: 560, height: 260)) {
            let words = AppQuestionWords(question, serviceName: "Notion")
            NConfirm(words.title, message: words.message, confirmTitle: words.confirm, onConfirm: {}, onCancel: {})
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .nocthlyEnvironment()
        }
    }
}
