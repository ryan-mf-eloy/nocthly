import AssistantFeature
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The floating pill below the panel: one icon per screen, with the name of the current one. Beside it the way to close
/// the panel, or to keep it if a click outside closes it. In the settings there is also the way out of the app, which has
/// no icon in the Dock and no menu to quit from.
struct NavigationBar: View {
    let notch: NotchModel
    let assistant: AssistantSession
    let route: NotchRoute
    let onQuit: @MainActor () -> Void

    var body: some View {
        HStack(spacing: Self.spacing) {
            NPill(
                NotchRoute.Tab.allCases.map { NOption($0, $0.title, symbol: $0.symbol, hasBadge: $0 == .assistant && assistant.hasNews) },
                selection: route.tab, label: L("Telas do Nocthly", "Nocthly screens")
            ) { tab in
                // A second click goes back to the top of the same screen.
                notch.send(.open(NotchRoute(tab: tab)))
            }
            round(side)
            if route.tab == .settings {
                round(NIconButton("power", label: L("Encerrar o Nocthly", "Quit Nocthly"), kind: .ghost, side: Self.side, action: onQuit))
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        // As much room at the left as the buttons take at the right: the pill stays under the camera.
        .padding(.leading, (Self.side + Self.spacing) * (route.tab == .settings ? 2 : 1))
        .environment(\.nHasKeyboard, notch.hasKeyboard)
        .nAnimation(.route, value: route.tab)
    }

    /// What the name of an icon needs below the bar: its bubble, the gap above it and the margin below it.
    static let roomForNames: CGFloat = 40
    private static let side: CGFloat = 36
    private static let spacing = NTheme.Space.xs + 2

    private var side: NIconButton {
        guard notch.closesOnOutsideClick else {
            return NIconButton("chevron.up", label: L("Fechar", "Close"), kind: .ghost, side: Self.side) { notch.send(.close) }
        }
        return NIconButton(
            notch.isPinned ? "pin.fill" : "pin",
            label: notch.isPinned ? L("Soltar o painel", "Unpin the panel") : L("Manter o painel aberto", "Keep the panel open"),
            kind: .ghost, side: Self.side, isSelected: notch.isPinned
        ) { notch.isPinned.toggle() }
    }

    private func round(_ button: NIconButton) -> some View {
        button
            .background(NTheme.panel, in: Circle())
            .overlay { Circle().strokeBorder(NTheme.line, lineWidth: NTheme.hairline) }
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
        case .clipboard: L("Copiados", "Clipboard")
        case .connections: L("Conexões", "Connections")
        case .settings: L("Ajustes", "Settings")
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .assistant: "bubble"
        case .meetings: "waveform"
        case .notes: "doc.text"
        case .captures: "viewfinder"
        case .clipboard: "doc.on.clipboard"
        case .connections: "square.grid.2x2"
        case .settings: "gearshape"
        }
    }
}
