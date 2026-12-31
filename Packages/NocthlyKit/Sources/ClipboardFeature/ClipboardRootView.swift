import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Everything that was copied, one click away from being copied again.
public struct ClipboardRootView: View {
    @State private var model: ClipboardModel

    public init(services: AppServices, notch: NotchModel, settings: SettingsStore) {
        self.init(model: ClipboardModel(services: services, notch: notch, settings: settings))
    }

    init(model: ClipboardModel) { _model = State(initialValue: model) }

    public var body: some View {
        ClipboardView(model: model)
            .task(id: model.request) { await model.load() }
            .task { await model.follow() }
            .task { await model.followStatus() }
    }
}
