import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The meetings area. Place it over the whole expanded panel, notch strip included: its first line leaves room for the
/// camera housing in the middle.
public struct MeetingsRootView: View {
    @State private var model: MeetingsModel

    public init(services: AppServices, notch: NotchModel, settings: SettingsStore) {
        self.init(model: MeetingsModel(services: services, notch: notch, settings: settings))
    }

    init(model: MeetingsModel) { _model = State(initialValue: model) }

    public var body: some View {
        NPages(model.screen.id, depth: model.depth) { _ in screen }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .nToast($model.toast)
            .task { await model.followLive() }
            .onChange(of: model.notch.state.route) { model.settle() }
            .onChange(of: model.desk.request) { model.settle() }
            .onDisappear { model.leave() }
    }

    @ViewBuilder
    private var screen: some View {
        switch model.screen {
        case .waiting: Color.clear
        case .list: MeetingListView(model: model, list: model.list)
        case .consent(let consent): ConsentView(model: model, consent: consent)
        case .live(let live): LiveMeetingView(model: model, live: live)
        case .past(let past): PastMeetingView(model: model, past: past)
        }
    }
}
