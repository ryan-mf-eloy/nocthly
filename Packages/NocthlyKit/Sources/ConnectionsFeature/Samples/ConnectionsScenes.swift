import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import SwiftUI

/// Every state of the connections screen that is worth looking at.
public enum ConnectionsScenes {
    public static func all() -> [SnapshotScene] { list + adding + details + questions }

    private static var list: [SnapshotScene] {
        [
            scene("list", SampleConnections(SampleStates.all)) { model in
                model.settings.settings.ai.alwaysAllowedTools = ["notion_notion-create-comment", "files_write_file"]
            },
            scene("empty", SampleConnections()),
            scene("loading", SampleConnections(isSilent: true)),
            scene("allowed", SampleConnections(SampleStates.all)) { model in
                model.settings.settings.ai.alwaysAllowedTools = [
                    "notion_notion-create-comment", "files_write_file", "nocthly_create_note",
                ]
                model.go(to: .allowed)
            },
        ]
    }

    private static var adding: [SnapshotScene] {
        [
            scene("one-click", SampleConnections(answer: .authorizing)) { $0.open(SampleCatalog.entry("notion")) },
            scene("one-click-failed", SampleConnections(answer: .failed(message: L(
                "O login não foi concluído a tempo.", "The sign-in was not finished in time."
            )))) { $0.open(SampleCatalog.entry("linear")) },
            scene("own-client", SampleConnections()) { $0.open(SampleCatalog.entry("slack")) },
            scene("own-client-waiting", SampleConnections(answer: .authorizing)) { model in
                model.open(SampleCatalog.entry("google-calendar"))
                model.setup?.form[.clientID] = "482913.apps.googleusercontent.com"
                model.setup?.form[.clientSecret] = "secret"
                model.setup?.submit()
            },
            scene("token-missing", SampleConnections()) { model in
                model.open(SampleCatalog.entry("github"))
                model.setup?.submit()
            },
            scene("token-refused", SampleConnections(answer: .failed(message: L(
                "O GitHub recusou o token.", "GitHub refused the token."
            )))) { model in
                model.open(SampleCatalog.entry("github"))
                model.setup?.form[.token] = "github_pat_1"
                model.setup?.submit()
            },
            scene("custom-web", SampleConnections()) { model in
                model.openCustom(.web)
                model.custom.address = "https://mcp.exemplo.com.br/mcp"
                model.custom.signIn = .key
            },
            scene("custom-oauth", SampleConnections()) { model in
                model.openCustom(.web)
                model.custom.address = "https://mcp.exemplo.com.br/mcp"
                model.custom.clientID = "nocthly-ana"
            },
            scene("custom-command", SampleConnections()) { model in
                model.openCustom(.command)
                model.custom.command = "npx -y @modelcontextprotocol/server-filesystem ~/Documents"
                model.custom.variables = [.init(name: "API_KEY", value: "secret"), .init(name: "LOG_LEVEL", value: "info")]
            },
            scene("command-review", SampleConnections()) { model in
                model.openCustom(.command)
                model.custom.command = "npx -y @modelcontextprotocol/server-filesystem '/Users/ana/Meus documentos' --read-only"
                model.custom.variables = [.init(name: "API_KEY", value: "secret")]
                model.submitCustom()
            },
            scene("import", SampleConnections()) { $0.openImport() },
            scene("import-review", SampleConnections([SampleStates.files], found: SampleStates.found)) { model in
                model.apply([SampleStates.files])
                model.openImport()
                model.importText = "{}"
                model.readImport()
            },
        ]
    }

    private static var details: [SnapshotScene] {
        [
            detail("detail", SampleStates.notion),
            detail("detail-custom", SampleStates.files),
            detail("detail-failed", SampleStates.github),
            detail("detail-signing-in", SampleStates.linear),
            detail("detail-off", SampleStates.slack),
            detail("remove", SampleStates.notion) { $0.ask(.remove) },
        ]
    }

    private static var questions: [SnapshotScene] {
        [certificate("certificate", isChange: false), certificate("certificate-changed", isChange: true)]
    }

    private static func detail(
        _ name: String, _ state: ConnectionState, prepare: @escaping (ConnectionsModel) -> Void = { _ in }
    ) -> SnapshotScene {
        scene(name, SampleConnections([state])) { model in
            model.apply([state])
            model.go(to: .detail(state.id))
            prepare(model)
        }
    }

    private static func certificate(_ name: String, isChange: Bool) -> SnapshotScene {
        let desk = CertificateDesk()
        Task {
            await desk.ask(CertificateQuestion(
                connectionName: "Obsidian", address: "127.0.0.1:27124",
                fingerprint: (0..<32).map { String(format: "%02X", ($0 * 37 + 11) % 256) }.joined(separator: ":"), isChange: isChange
            ))
        }
        return scene(name, SampleConnections(SampleStates.all), desk: desk)
    }

    private static func scene(
        _ name: String, _ connections: SampleConnections, desk: CertificateDesk = CertificateDesk(),
        prepare: (ConnectionsModel) -> Void = { _ in }
    ) -> SnapshotScene {
        var services = AppServices.demo()
        services.connections = connections
        let model = ConnectionsModel(services: services, notch: NotchModel(), settings: settings())
        prepare(model)
        return SnapshotScene("connections-\(name)", size: NotchLayout.size(for: .connections)) {
            ConnectionsRootView(model: model).certificateQuestion(desk).nocthlyEnvironment()
        }
    }

    /// A new store puts the language of the system back, and the scenes are drawn in both.
    private static func settings() -> SettingsStore {
        let language = AppLanguage.current
        let store = SettingsStore(fileURL: nil)
        store.settings.general.language = language
        return store
    }
}
