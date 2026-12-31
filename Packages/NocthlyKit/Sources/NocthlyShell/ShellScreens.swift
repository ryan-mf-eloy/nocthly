import AssistantFeature
import CaptureFeature
import ClipboardFeature
import ConnectionsFeature
import HomeFeature
import MeetingsFeature
import NocthlyCore
import NocthlyDesign
import NocthlyNotch
import NocthlyShortcuts
import NotesFeature
import PlayerFeature
import ProjectsFeature
import SettingsFeature
import SwiftUI

/// What every place in the notch needs to draw itself.
struct ShellContext {
    let services: AppServices
    let notch: NotchModel
    let settings: SettingsStore
    let certificates: CertificateDesk
    let assistant: AssistantSession
    let captures: CaptureFlow
    let widgetAppView: @MainActor (WidgetModel) -> AnyView
    let askToQuit: @MainActor () -> Void
}

/// The open panel: one screen, whose header is beside the camera housing.
///
/// Equal while the screen is the same. The shape asks for its content at every change of size, finger events included.
struct PanelView: View, nonisolated Equatable {
    let context: ShellContext
    let route: NotchRoute

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.route == rhs.route }

    var body: some View {
        PanelScreen(context: context, route: route)
            .equatable()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) { PanelNotice(context: context) }
            .certificateQuestion(context.certificates)
            .environment(\.widgetAppView, context.widgetAppView)
            .environment(context.captures)
            .environment(\.captureKeys, captureKeys)
            .environment(\.nHasKeyboard, context.notch.hasKeyboard)
            .environment(\.nWritingTurn, context.notch.writingTurn)
            .environment(\.nReturnKeyboard) { [notch = context.notch] in notch.returnKeyboard() }
            .modifier(ShellStyle(settings: context.settings))
    }

    private var captureKeys: CaptureKeys {
        let store = HotkeyStore.shared
        return CaptureKeys(area: store.keys(for: .screenshot).joined(), record: store.keys(for: .record).joined())
    }
}

/// Apart from the panel, which is drawn again whenever anything in the state of the notch changes: making a screen again
/// makes its model again too, only to throw it away, and compares everything in it.
private struct PanelScreen: View, nonisolated Equatable {
    let context: ShellContext
    let route: NotchRoute

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.route == rhs.route }

    var body: some View {
        let services = context.services, notch = context.notch, settings = context.settings
        switch route {
        case .home:
            HomeRootView(services: services, notch: notch, settings: settings, askShortcut: HotkeyStore.shared.keys(for: .ask).joined())
        case .assistant: AssistantRootView(services: services, notch: notch, settings: settings, session: context.assistant)
        case .meetings: MeetingsRootView(services: services, notch: notch, settings: settings)
        case .notes: NotesRootView(services: services, notch: notch, settings: settings)
        case .captures: CaptureRootView(services: services, notch: notch, settings: settings)
        case .clipboard: ClipboardRootView(services: services, notch: notch, settings: settings)
        case .player: PlayerRootView(services: services, notch: notch, settings: settings)
        case .projects: ProjectsRootView(services: services, notch: notch, settings: settings)
        case .connections: ConnectionsRootView(services: services, notch: notch, settings: settings)
        case .settings, .onboarding:
            SettingsRootView(
                services: services, notch: notch, settings: settings,
                moveFiles: services.storageMover.map { mover in { @Sendable in try await mover.move(from: $0, to: $1) } }
            )
        }
    }
}

/// A notice that arrives while the panel is open drops inside it: behind it nobody would see it.
private struct PanelNotice: View {
    let context: ShellContext

    var body: some View {
        let notch = context.notch
        ZStack(alignment: .top) {
            if let peek = notch.state.notice {
                let size = NotchLayout.size(for: .peek(peek), notch: .zero)
                context.notice(peek)
                    .frame(width: size.width, height: size.height)
                    .floatingSurface(cornerRadius: NTheme.Radius.popover)
                    .shadow(color: .black.opacity(0.5), radius: 24, y: 8)
                    .onHover { notch.holdNotice($0) }
                    // By the time it is gone the pointer may be over the next one.
                    .onDisappear { if notch.state.heldNotice == peek.id { notch.holdNotice(false) } }
                    .id(peek.id)
                    .transition(.floating.combined(with: .offset(y: -16)))
            }
        }
        .padding(.top, notch.notchSize.height + NTheme.Space.s)
        .nAnimation(.control, value: notch.state.notice?.id)
    }
}

struct PanelBackground: View {
    let settings: SettingsStore
    let backdrop: NotchBackdrop

    private var isOpen: Bool { if case .expanded = backdrop.phase { true } else { false } }

    var body: some View {
        NotchBackground(
            appearance: settings.settings.appearance, topRadius: backdrop.topRadius, bottomRadius: backdrop.bottomRadius,
            notchHeight: backdrop.notchSize.height, isActive: isOpen
        )
    }
}
