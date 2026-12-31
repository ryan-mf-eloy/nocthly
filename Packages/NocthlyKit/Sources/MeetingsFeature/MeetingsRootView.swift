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
        ZStack(alignment: .top) {
            screen
                .id(model.screen.id)
                .transition(.opacity.combined(with: .offset(y: 6)))
        }
        .padding(.top, 6)
        .padding(.horizontal, NTheme.Space.xxxl)
        .padding(.bottom, NTheme.Space.l + 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .nAnimation(.route, value: model.screen.id)
        .nToast($model.toast)
        .task { await model.followLive() }
        .task { await model.followMentions() }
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
