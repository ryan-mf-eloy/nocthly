import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import SwiftUI

/// Every state of the connections screen that is worth looking at, as tall as the panel makes itself for it.
public enum ConnectionsScenes {
    public static func all() -> [SnapshotScene] {
        list + accounts + searches + calendars + field + connecting + setup + details + questions + certificates
    }

    private static var list: [SnapshotScene] {
        [
            scene("list", SampleConnections(SampleStates.all), height: 384),
            scene("many", SampleConnections(SampleStates.many), height: 528),
            scene("add", SampleConnections(SampleStates.all), height: 416) { model in
                model.apply(SampleStates.all)
                model.tab = .add
            },
            scene("empty", SampleConnections(), height: 416),
            scene("none", SampleConnections(), height: 268, change: { $0.calendarDesk = nil }) { model in
                model.apply([])
                model.tab = .connected
            },
            scene("offline", SampleConnections(SampleStates.offline), height: 304),
            scene("secrets-closed", SampleConnections(SampleStates.secretsClosed), height: 300, change: { $0.secretsDesk = .closed }),
        ]
    }

    private static var accounts: [SnapshotScene] {
        [
            opened("accounts", "gmail", [SampleStates.notion, SampleStates.granola] + SampleStates.gmails, height: 350),
            // It opens as well with one, to see whose it is and to add another.
            opened("account-alone", "gmail", [SampleStates.gmails[0], SampleStates.granola], height: 280),
            opened("accounts-nameless", "linear", SampleStates.linears + [SampleStates.notion], height: 314),
            opened("account-there", "gmail", [SampleStates.notion, SampleStates.granola] + SampleStates.gmails, height: 350) {
                $0.tellOfTwin(SampleStates.gmails[0])
            },
        ]
    }

    private static var searches: [SnapshotScene] {
        [
            scene("search", SampleConnections(SampleStates.many), height: 216) { model in
                model.apply(SampleStates.many)
                model.search = "gmail"
            },
            scene("search-nothing", SampleConnections(SampleStates.many), height: 236) { model in
                model.apply(SampleStates.many)
                model.search = "xyz"
            },
        ]
    }

    private static func opened(
        _ name: String, _ service: String, _ states: [ConnectionState], height: CGFloat, prepare: @escaping (ConnectionsModel) -> Void = { _ in }
    ) -> SnapshotScene {
        scene(name, SampleConnections(states), height: height) { model in
            model.apply(states)
            model.opened = [service]
            prepare(model)
        }
    }

    private static var field: [SnapshotScene] {
        [
            pasted("offer", "", clipboard: "https://mcp.linear.com/mcp", height: 416),
            pasted("pasted-service", "https://mcp.linear.com/mcp", height: 460),
            pasted("pasted-connected", "notion", height: 460),
            pasted("pasted-address", "https://mcp.exemplo.com.br/mcp", height: 460),
            pasted("pasted-key", "https://mcp.exemplo.com.br/mcp", height: 496) { $0.usesKey = true },
            pasted("pasted-command", "npx -y @modelcontextprotocol/server-filesystem ~/Documents", height: 460),
            pasted("pasted-many", SampleStates.configuration, height: 514),
            pasted("pasted-unclear", "github.com/acme/mcp-server", height: 452),
        ]
    }

    /// The logo goes from the catalogue to the list, the browser opens, and a tick is drawn.
    private static var connecting: [SnapshotScene] {
        [connecting(1, nil), connecting(2, .connecting), connecting(3, .authorizing), connecting(4, .connected(toolCount: 9))]
    }

    private static func connecting(_ moment: Int, _ status: ConnectionStatus?) -> SnapshotScene {
        scene(
            "connecting-\(moment)", SampleConnections([SampleStates.granola], answer: status ?? .connecting), height: moment == 1 ? 416 : 204,
            // The tick is only there for a moment, so it starts when the scene does.
            onAppear: { if status != nil { $0.open(SampleCatalog.entry("notion")) } },
            prepare: { model in
                model.apply([SampleStates.granola])
                if status == nil { model.tab = .add }
            }
        )
    }

    private static var setup: [SnapshotScene] {
        [
            guide("setup-slack", "slack"),
            guide("setup-google", "google-calendar"),
            guide("setup-obsidian", "obsidian"),
            guide("setup-vaults", "obsidian", [SampleStates.vault], height: 300, vaults: SampleVaults()),
            guide("setup-vaults-port", "obsidian", [SampleStates.vault], height: 340, vaults: SampleVaults()) { setup in
                setup.connect(SampleVaults.list[1])
            },
            guide("setup-vaults-key", "obsidian", [SampleStates.vault], height: 300, vaults: SampleVaults()) { setup in
                setup.vaults?.isManual = true
                setup.advance()
            },
            // Two ways into one service, and the first is a click when this copy came with its own app.
            guide("setup-figma", "figma"),
            guide("setup-figma-app", "figma") { setup in
                if let way = setup.otherWays.first { setup.use(way) }
                setup.advance()
            },
            guide("setup-github", "github"),
            guide("setup-github-fields", "github") { $0.advance() },
            guide("setup-github-shipped", SampleCatalog.gitHub(shipped: true)),
            guide("setup-github-token", "github", height: 292) { $0.use(SampleCatalog.gitHubByToken) },
            guide("setup-github-more", "github", height: 292) {
                $0.use(SampleCatalog.gitHubByToken)
                $0.choice = 1
            },
            // Another account with the app that is there already, and the way out when the company refuses it.
            guide("setup-another", "gmail", SampleStates.gmails, answer: .authorizing),
            guide("setup-another-failed", "gmail", SampleStates.gmails, answer: .failed(message: L(
                "O login não foi concluído a tempo.", "The sign-in was not finished in time."
            ))),
            guide("setup-paste", "slack", clipboard: "7184920365.8102937465") { $0.advance() },
            guide("setup-paste-half", "slack") { setup in
                setup.advance()
                setup.paste = "7184920365.8102937465"
            },
            guide("setup-paste-google", "gmail", height: 314) { $0.advance() },
            guide("setup-waiting", "slack", answer: .authorizing, prepare: fill),
            guide("setup-failed", "slack", answer: .failed(message: L(
                "O login não foi concluído a tempo.", "The sign-in was not finished in time."
            )), height: 312, prepare: fill),
            guide("setup-done", "slack", answer: .connected(toolCount: 14), prepare: fill),
        ]
    }

    private static func fill(_ setup: SetupModel) {
        setup.advance()
        setup.paste = "Client ID: 7184920365.8102937465 Client Secret: 0a1b2c3d4e5f60718293a4b5c6d7e8f9"
    }

    private static var details: [SnapshotScene] {
        [
            detail("detail", SampleStates.notion, height: 340),
            detail("detail-open", SampleStates.allowing[0], height: 508, open: [.write]),
            detail("detail-custom", SampleStates.files, height: 388),
            scene("detail-account", SampleConnections(SampleStates.gmails), height: 252) { model in
                model.apply(SampleStates.gmails)
                model.go(to: .detail(SampleStates.gmails[1].id))
            },
            detail("detail-key", SampleStates.github, height: 190),
            detail("detail-sign-in", SampleStates.gmail, height: 190),
            detail("detail-closed-app", SampleStates.obsidian, height: 190),
            detail("detail-waiting", SampleStates.linear, height: 190),
            detail("detail-off", SampleStates.slack, height: 140),
            rename,
            detail("remove", SampleStates.notion, height: 340) { $0.ask(.remove) },
        ]
    }

    /// Starts once the page is there, as it does for the person. The window of a scene has no keyboard.
    private static var rename: SnapshotScene {
        scene(
            "detail-rename", SampleConnections([SampleStates.notion]), height: 340, hasKeyboard: false,
            onAppear: { $0.startRenaming(SampleStates.notion.id) },
            prepare: { model in
                model.apply([SampleStates.notion])
                model.go(to: .detail(SampleStates.notion.id))
            }
        )
    }

    private static var questions: [SnapshotScene] {
        [
            scene("review", SampleConnections(), height: 330) { model in
                model.paste = "API_KEY=sk-123 REGION= npx -y @modelcontextprotocol/server-filesystem '/Users/ana/Meus documentos' --read-only"
                model.submitPaste()
            },
            scene("review-key", SampleConnections(), height: 240) { model in
                model.paste = "npx -y weather-mcp --api-key 8f3a91c2"
                model.submitPaste()
            },
            scene("review-many", SampleConnections([SampleStates.files]), height: 460) { model in
                model.apply([SampleStates.files])
                model.paste = SampleStates.configuration
                model.submitPaste()
            },
            scene("server-web", SampleConnections([web]), height: 303) { model in
                model.apply([web])
                model.edit(web, signIn: .browser)
            },
            scene("server-command", SampleConnections([SampleStates.files]), height: 254) { model in
                model.apply([SampleStates.files])
                model.edit(SampleStates.files)
            },
        ]
    }

    private static var web: ConnectionState {
        ConnectionState(
            config: ConnectionConfig(
                id: SampleStates.uuid(30), name: "Exemplo", transport: .http(url: SampleCatalog.url("https://mcp.exemplo.com.br/mcp")), auth: .oauth
            ),
            status: .disconnected
        )
    }

    private static var certificates: [SnapshotScene] {
        [certificate("certificate", isChange: false), certificate("certificate-changed", isChange: true)]
    }

    // MARK: Calendars

    private static var calendars: [SnapshotScene] {
        [
            calendars("calendars", height: 418) { $0.settings.settings.calendars.hidden = ["g3", "l2"] },
            // As it is built without being registered anywhere.
            calendars("calendars-mac", SampleCalendars(routes: [], accounts: [DemoData.calendars[0], DemoData.calendars[2]]), height: 276),
            calendars("calendars-empty", SampleCalendars(routes: [], accounts: []), isAllowed: false, height: 150),
            // The scenes are made long before their picture is taken.
            calendars("calendars-settings", heartbeat: .seconds(3600), height: 344) { $0.services.calendarDesk?.addToMac { _ in } },
            calendars("calendars-browser", SampleCalendars { try await Task.sleep(for: .seconds(3600)) }, height: 344) {
                $0.services.calendarDesk?.signIn(.outlook)
            },
            calendars("calendars-arrived", height: 344) { $0.services.calendarDesk?.signIn(.outlook) },
            calendars("calendars-nothing", heartbeat: .milliseconds(1), height: 344) { $0.services.calendarDesk?.addToMac { _ in } },
            calendars("calendars-approval", SampleCalendars { throw CalendarSignInFailure.needsAdministrator }, height: 344) {
                $0.services.calendarDesk?.signIn(.outlook)
            },
            calendars("calendars-refused", SampleCalendars { throw CalendarSignInFailure.refused }, height: 344) {
                $0.services.calendarDesk?.signIn(.google)
            },
            calendars("calendars-trouble", SampleCalendars(accounts: SampleCalendars.expired), height: 448),
            calendars("calendars-shared", SampleCalendars(accounts: SampleCalendars.shared), height: 250),
            calendars("calendars-shared-adding", SampleCalendars(accounts: SampleCalendars.shared), height: 260) { $0.sharingAccount = "google" },
            calendars("calendars-remove", height: 418) { $0.askToRemove(DemoData.calendars[1]) },
        ]
    }

    private static func calendars(
        _ name: String, _ sample: SampleCalendars = SampleCalendars(), isAllowed: Bool = true, heartbeat: Duration = .seconds(2), height: CGFloat,
        prepare: @escaping (ConnectionsModel) -> Void = { _ in }
    ) -> SnapshotScene {
        let permissions = SamplePermissions(calendar: isAllowed ? .granted : .notDetermined)
        // What only lasts a moment stays for the picture.
        let desk = CalendarDesk(sample.calendar, own: sample, permissions: permissions, heartbeat: heartbeat, celebration: .seconds(3600))
        return scene(name, SampleConnections(), height: height, change: { services in
            services.permissions = permissions
            services.calendar = sample.calendar
            services.calendarDesk = desk
        }) { model in
            model.go(to: .calendars)
            prepare(model)
        }
    }

    // MARK: Making them

    private static func pasted(
        _ name: String, _ text: String, clipboard: String? = nil, height: CGFloat, prepare: @escaping (ConnectionsModel) -> Void = { _ in }
    ) -> SnapshotScene {
        let states = [SampleStates.notion, SampleStates.granola]
        return scene(name, SampleConnections(states), clipboard: clipboard, height: height) { model in
            model.apply(states)
            model.tab = .add
            model.paste = text
            if text.isEmpty { model.offerClipboard() }
            prepare(model)
        }
    }

    private static func guide(
        _ name: String, _ service: String, _ states: [ConnectionState] = [], answer: ConnectionStatus = .connecting, clipboard: String? = nil, height: CGFloat = 272,
        vaults: SampleVaults? = nil, prepare: @escaping (SetupModel) -> Void = { _ in }
    ) -> SnapshotScene {
        guide(name, SampleCatalog.entry(service), states, answer: answer, clipboard: clipboard, height: height, vaults: vaults, prepare: prepare)
    }

    private static func guide(
        _ name: String, _ service: CatalogEntry, _ states: [ConnectionState] = [], answer: ConnectionStatus = .connecting, clipboard: String? = nil, height: CGFloat = 272,
        vaults: SampleVaults? = nil,
        prepare: @escaping (SetupModel) -> Void = { _ in }
    ) -> SnapshotScene {
        scene(name, SampleConnections(states, answer: answer), clipboard: clipboard, height: height, change: { $0.vaults = vaults }) { model in
            model.apply(states)
            model.open(service)
            guard let setup = model.setup else { return }
            // The tick would lead to the connection before the picture is taken.
            setup.onDone = nil
            prepare(setup)
            model.offerClipboard()
        }
    }

    private static func detail(
        _ name: String, _ state: ConnectionState, height: CGFloat, open: Set<ToolAccess> = [],
        prepare: @escaping (ConnectionsModel) -> Void = { _ in }
    ) -> SnapshotScene {
        scene(name, SampleConnections([state]), height: height, open: open) { model in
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
        return scene(name, SampleConnections(SampleStates.all), height: 384, desk: desk)
    }

    private static func scene(
        _ name: String, _ connections: SampleConnections, clipboard: String? = nil, height: CGFloat, open: Set<ToolAccess> = [],
        desk: CertificateDesk = CertificateDesk(), hasKeyboard: Bool = true, onAppear: @escaping (ConnectionsModel) -> Void = { _ in },
        change: (inout AppServices) -> Void = { _ in }, prepare: (ConnectionsModel) -> Void = { _ in }
    ) -> SnapshotScene {
        var services = AppServices.demo()
        services.connections = connections
        change(&services)
        let model = ConnectionsModel(
            services: services, notch: NotchModel(), settings: settings(), clipboard: SampleClipboard(content: clipboard)
        )
        prepare(model)
        return SnapshotScene("connections-\(name)", size: CGSize(width: NotchLayout.panelWidth, height: height)) {
            ConnectionsRootView(model: model, open: open).certificateQuestion(desk).nocthlyEnvironment()
                .environment(\.nHasKeyboard, hasKeyboard).onAppear { onAppear(model) }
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
