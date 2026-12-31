import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import NocthlyMCP
import NocthlyNotch
import SwiftUI

/// The real notch, with the real screens and sample data, in the moments that no single screen shows.
public enum ShellScenes {
    public static func all() -> [SnapshotScene] {
        [
            scene("shell-home", .expanded(.home), height: 520),
            scene("shell-assistant-gradient", .expanded(.assistant(conversation: DemoData.conversationID)), height: 640) {
                $0.settings.appearance.background = .gradient
                $0.settings.appearance.translucency = 0.8
            },
            scene("shell-greeting", .compact(.greeting), height: 120),
            scene("shell-meeting-compact", .compact(.meeting(id: DemoData.meetingID, startedAt: .now)), height: 120),
            scene("shell-permission-compact", .compact(.permission(.microphone)), height: 120),
            scene("shell-assistant-compact", .compact(.agentWorking(conversation: DemoData.conversationID, label: "")), height: 120),
            scene("shell-settings", .expanded(.settings(.general)), height: 590),
            scene("shell-notice", .expanded(.notes(note: nil)), height: 590, notice: approval),
            scene("shell-peek-answer", .peek(called), height: 280),
            scene("shell-peek-approval", .peek(approval), height: 200),
            scene("shell-certificate", .expanded(.connections), height: 640, question: LocalCertificateRequest(
                connectionName: "Obsidian", address: "127.0.0.1:27124",
                fingerprint: "3A:9F:41:C7:08:5D:E2:B6:77:10:AC:94:F3:2B:68:D1:5E:C0:87:39:1D:FA:44:B2:96:0E:7C:A5:DB:63:18:F0",
                isChange: false
            )),
        ]
    }

    private static var called: Peek {
        Peek(
            symbol: "person.wave.2.fill", title: L("Para quando fica a migração dos relatórios?", "When will the reports be migrated?"),
            message: L(
                "A migração está prevista para a primeira quinzena de março. Os relatórios de vendas vão antes, e o financeiro só depois do fechamento do mês. O plano está na nota “Migração”.",
                "The migration is planned for the first half of March. The sales reports go first, and finance only after the month is closed. The plan is in the note “Migration”."
            ),
            leadsWithMessage: true,
            actions: [
                .init(id: "copy", title: L("Copiar resposta", "Copy answer"), isPrimary: true),
                .init(id: "open", title: L("Ver na reunião", "See in meeting")),
            ],
            duration: nil
        )
    }

    private static var approval: Peek {
        Peek(
            symbol: "hand.raised", service: "linear", title: L("Deixar o Linear criar uma tarefa?", "Let Linear create an issue?"),
            message: L("Revisar o contrato com o jurídico", "Review the contract with legal"),
            actions: [
                .init(id: "review", title: L("Revisar", "Review"), isPrimary: true), .init(id: "deny", title: L("Negar", "Deny")),
            ],
            duration: nil
        )
    }

    private static func scene(
        _ name: String, _ phase: NotchPhase, height: CGFloat, question: LocalCertificateRequest? = nil, notice: Peek? = nil,
        adjust: (SettingsStore) -> Void = { _ in }
    ) -> SnapshotScene {
        let settings = SettingsStore(fileURL: nil)
        adjust(settings)
        let foundation = ShellFoundation(settings: settings)
        if case .expanded(let route) = phase { foundation.notch.send(.open(route)) }
        let shell = Shell(foundation, services: .demo())
        if let notice { foundation.notch.send(.show(notice)) }
        foundation.notch.notchSize = NotchScenes.sampleNotch
        var scene = NotchScenes.scene(name, phase, height: height, model: foundation.notch, slots: shell.context.slots)
        // Asked once the scene is on: the scenes are all made before the first is drawn, and an old question expires.
        if let question { scene.view = AnyView(scene.view.task { _ = await foundation.confirmCertificate(question) }) }
        return scene
    }
}
