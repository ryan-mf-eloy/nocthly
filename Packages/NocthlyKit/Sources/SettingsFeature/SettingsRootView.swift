import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What the app can ask of the settings from outside the screen.
public enum SettingsActions {
    /// Keeps the text that is being written for the assistant, and what is still on its way. Await it before quitting.
    public static func finishSaving() async { await PersonalModel.finishSaving() }
}

/// The settings and the first run, whichever the notch is asking for.
public struct SettingsRootView: View {
    private enum Screen: Equatable {
        case settings(SettingsSection)
        case onboarding

        init?(_ route: NotchRoute) {
            switch route {
            case .settings(let section): self = .settings(section)
            case .onboarding: self = .onboarding
            default: return nil
            }
        }
    }

    @State private var model: SettingsModel
    @State private var onboarding: OnboardingModel
    /// What was on screen when the notch went somewhere else, drawn while this view leaves.
    @State private var last: Screen = .settings(.general)
    private let notch: NotchModel

    /// - Parameter moveFiles: takes what is in one general folder to another and tells how many files went. Without it
    ///   nothing is offered when the folder changes.
    public init(
        services: AppServices, notch: NotchModel, settings: SettingsStore,
        moveFiles: (@Sendable (_ from: URL, _ to: URL) async throws -> Int)? = nil
    ) {
        let model = SettingsModel(services: services, notch: notch, settings: settings, mover: moveFiles)
        self.init(model: model, onboarding: OnboardingModel(shared: model))
    }

    init(model: SettingsModel, onboarding: OnboardingModel) {
        notch = model.notch
        _model = State(initialValue: model)
        _onboarding = State(initialValue: onboarding)
    }

    public var body: some View {
        let current = Screen(notch.state.route)
        ZStack {
            switch current ?? last {
            case .settings(let section): SettingsView(model: model, section: section).transition(.opacity)
            case .onboarding: OnboardingView(model: onboarding).transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: current, initial: true) { _, screen in
            if let screen { last = screen }
        }
    }
}
