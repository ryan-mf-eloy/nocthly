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
            scene("shell-meeting-compact", .compact(.meeting(id: DemoData.meetingID, startedAt: .now)), height: 120),
            scene("shell-assistant-compact", .compact(.agentWorking(conversation: DemoData.conversationID, label: "")), height: 120),
            scene("shell-certificate", .expanded(.connections), height: 640, question: LocalCertificateRequest(
                connectionName: "Obsidian", address: "127.0.0.1:27124",
                fingerprint: "3A:9F:41:C7:08:5D:E2:B6:77:10:AC:94:F3:2B:68:D1:5E:C0:87:39:1D:FA:44:B2:96:0E:7C:A5:DB:63:18:F0",
                isChange: false
            )),
        ]
    }

    private static func scene(
        _ name: String, _ phase: NotchPhase, height: CGFloat, question: LocalCertificateRequest? = nil,
        adjust: (SettingsStore) -> Void = { _ in }
    ) -> SnapshotScene {
        let settings = SettingsStore(fileURL: nil)
        adjust(settings)
        let foundation = ShellFoundation(settings: settings)
        if case .expanded(let route) = phase { foundation.notch.send(.open(route)) }
        let shell = Shell(foundation, services: .demo())
        if let question { Task { _ = await foundation.confirmCertificate(question) } }
        foundation.notch.notchSize = NotchScenes.sampleNotch
        return NotchScenes.scene(name, phase, height: height, slots: shell.context.slots)
    }
}
