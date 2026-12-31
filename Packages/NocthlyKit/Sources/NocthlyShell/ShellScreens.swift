import AssistantFeature
import CaptureFeature
import ConnectionsFeature
import HomeFeature
import MeetingsFeature
import NocthlyCore
import NocthlyDesign
import NocthlyNotch
import NotesFeature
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
}

/// The open panel: the strip beside the camera housing and, below it, one screen.
struct PanelView: View {
    let context: ShellContext
    let route: NotchRoute

    var body: some View {
        let appearance = context.settings.settings.appearance
        VStack(spacing: 0) {
            // The other screens put their header beside the camera housing.
            if route == .home { Color.clear.frame(height: context.notch.notchSize.height) }
            screen.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .certificateQuestion(context.certificates)
        .nocthlyEnvironment(reducesMotion: appearance.reducesMotion)
        .environment(\.widgetAppView, context.widgetAppView)
        .environment(context.captures)
        // Strings are chosen when a view is drawn, so another language means drawing everything again.
        .id(context.settings.settings.general.language)
    }

    @ViewBuilder private var screen: some View {
        let services = context.services, notch = context.notch, settings = context.settings
        switch route {
        case .home: HomeRootView(services: services, notch: notch, settings: settings)
        case .assistant: AssistantRootView(services: services, notch: notch, settings: settings, session: context.assistant)
        case .meetings: MeetingsRootView(services: services, notch: notch, settings: settings)
        case .notes: NotesRootView(services: services, notch: notch, settings: settings)
        case .captures: CaptureRootView(services: services, notch: notch, settings: settings)
        case .connections: ConnectionsRootView(services: services, notch: notch, settings: settings)
        case .settings, .onboarding: SettingsRootView(services: services, notch: notch, settings: settings)
        }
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
