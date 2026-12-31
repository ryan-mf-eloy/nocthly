import AssistantFeature
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The floating pill below the panel: one icon per screen and the pin. In the settings, also the way out of the app,
/// which has no icon in the Dock and no menu to quit from.
struct NavigationBar: View {
    let notch: NotchModel
    let assistant: AssistantSession
    let route: NotchRoute
    let onQuit: @MainActor () -> Void

    var body: some View {
        HStack(spacing: NTheme.Space.s) {
            NPill(
                NotchRoute.Tab.allCases.map { NOption($0, $0.title, symbol: $0.symbol, hasBadge: $0 == .assistant && assistant.hasNews) },
                selection: route.tab, label: L("Telas do Nocthly", "Nocthly screens")
            ) { tab in
                // A second click goes back to the top of the same screen.
                notch.send(.open(NotchRoute(tab: tab)))
            }
            round(NIconButton(
                notch.isPinned ? "pin.fill" : "pin",
                label: notch.isPinned ? L("Soltar o painel", "Unpin the panel") : L("Manter o painel aberto", "Keep the panel open"),
                kind: .ghost, side: 36, isSelected: notch.isPinned
            ) { notch.isPinned.toggle() })
            if route.tab == .settings {
                round(NIconButton("power", label: L("Encerrar o Nocthly", "Quit Nocthly"), kind: .ghost, side: 36, action: onQuit))
            }
        }
    }

    private func round(_ button: NIconButton) -> some View {
        button
            .background(NTheme.panel.opacity(0.86), in: Circle())
            .overlay { Circle().strokeBorder(NTheme.line) }
    }
}

extension NotchRoute.Tab {
    var title: String {
        switch self {
        case .home: L("Início", "Home")
        case .assistant: L("Assistente", "Assistant")
        case .meetings: L("Reuniões", "Meetings")
        case .notes: L("Notas", "Notes")
        case .captures: L("Capturas", "Captures")
        case .connections: L("Conexões", "Connections")
        case .settings: L("Ajustes", "Settings")
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .assistant: "bubble.left.and.text.bubble.right"
        case .meetings: "waveform"
        case .notes: "note.text"
        case .captures: "viewfinder"
        case .connections: "point.3.connected.trianglepath.dotted"
        case .settings: "gearshape"
        }
    }
}
