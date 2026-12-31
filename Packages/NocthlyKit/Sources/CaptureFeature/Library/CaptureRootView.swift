import NocthlyCapture
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The captures screen: the history, or one capture open in the panel.
///
/// Put the app's `CaptureFlow` in the environment to open captures in a window and to stop recordings the same way
/// everywhere. Without it the screen uses `SystemActions` and `CaptureService`.
public struct CaptureRootView: View {
    private let services: AppServices
    private let notch: NotchModel
    private let settings: SettingsStore
    @State private var history: CaptureHistoryModel

    public init(services: AppServices, notch: NotchModel, settings: SettingsStore) {
        self.init(services: services, notch: notch, settings: settings, history: CaptureHistoryModel(services: services))
    }

    init(services: AppServices, notch: NotchModel, settings: SettingsStore, history: CaptureHistoryModel) {
        self.services = services
        self.notch = notch
        self.settings = settings
        _history = State(initialValue: history)
    }

    public var body: some View {
        ZStack {
            if case .captures(let id?) = notch.state.route {
                CaptureDetail(id: id, services: services, notch: notch, settings: settings, known: history.items.first { $0.id == id })
                    .id(id)
                    .transition(.opacity)
            } else {
                CaptureHistoryView(model: history, services: services, notch: notch, settings: settings)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .nAnimation(.route, value: notch.state.route)
        .task { await history.follow() }
        .task { await history.followRecording() }
        .task { await history.checkPermission() }
    }
}

/// Finds a capture and opens it with what suits its kind.
private struct CaptureDetail: View {
    private enum Content {
        case searching
        case image(AnnotationEditorModel)
        case video(RecordingDetailModel)
        case missing
    }

    let id: UUID
    let services: AppServices
    let notch: NotchModel
    let settings: SettingsStore
    let known: CaptureItem?
    @State private var content = Content.searching
    @Environment(CaptureFlow.self) private var flow: CaptureFlow?

    var body: some View {
        ZStack {
            switch content {
            case .searching: NSpinner(size: 20)
            case .image(let model):
                AnnotationEditorView(model: model, placement: .panel(notchHeight: notch.notchSize.height), onOpenWindow: openWindow(model))
                    .onDisappear { model.keepDraft() }
            case .video(let model):
                RecordingDetailView(model: model, notchHeight: notch.notchSize.height, onBack: goBack)
            case .missing:
                NEmptyState(
                    L("Esta captura não está mais no histórico", "This capture is no longer in the history"),
                    symbol: "photo.on.rectangle.angled", actionTitle: L("Ver capturas", "See captures"), action: goBack
                )
            }
        }
        .task {
            guard case .searching = content else { return }
            var item = known
            if item == nil {
                item = (try? await services.captures.captures(limit: CaptureHistoryModel.limit))?.first { $0.id == id }
            }
            guard !Task.isCancelled else { return }
            if let item, let flow, flow.isEditing(id) {
                goBack()
                notch.send(.close)
                return flow.openEditor(for: item)
            }
            content = item.map(open) ?? .missing
        }
    }

    private func open(_ item: CaptureItem) -> Content {
        switch item.kind {
        case .recording: return .video(RecordingDetailModel(item: item, services: services, notch: notch))
        case .screenshot:
            let model = AnnotationEditorModel(item: item, services: services, settings: settings, notch: notch)
            model.onClose = goBack
            return .image(model)
        }
    }

    private func goBack() { notch.send(.open(.captures(capture: nil))) }

    private func openWindow(_ model: AnnotationEditorModel) -> (@MainActor () -> Void)? {
        guard let flow else { return nil }
        return {
            // The window picks up the draft where the panel left it.
            model.keepDraft()
            notch.send(.close)
            flow.openEditor(for: model.item)
        }
    }
}
