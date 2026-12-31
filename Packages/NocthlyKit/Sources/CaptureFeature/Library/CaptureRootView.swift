import NocthlyCapture
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The captures screen: the library, or one capture open in the panel.
///
/// Put the app's `CaptureFlow` in the environment to open captures in a window and to stop recordings the same way
/// everywhere. Without it the screen uses `SystemActions` and `CaptureService`.
public struct CaptureRootView: View {
    private enum Page: Hashable {
        case library
        case capture(UUID)
    }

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
        NPages(page, depth: page == .library ? 0 : 1) { page in
            switch page {
            case .library: CaptureHistoryView(model: history, services: services, notch: notch, settings: settings)
            case .capture(let id): CaptureDetail(id: id, services: services, notch: notch, settings: settings, history: history)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await history.follow() }
        .task { await history.followRecording() }
        .task { await history.followPermission() }
    }

    private var page: Page {
        if case .captures(let id?) = notch.state.route { .capture(id) } else { .library }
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
    let history: CaptureHistoryModel
    @State private var content = Content.searching
    @Environment(CaptureFlow.self) private var flow: CaptureFlow?

    var body: some View {
        ZStack {
            switch content {
            case .searching: NScreen(notch, back: back) { LateSpinner(label: L("Abrindo a captura", "Opening the capture")) }
            case .image(let model):
                AnnotationEditorView(model: model, placement: .panel, onOpenWindow: openWindow(model))
                    .onAppear { model.appear() }
                    .onDisappear { model.disappear() }
            case .video(let model): RecordingDetailView(model: model, notch: notch)
            case .missing:
                NScreen(notch, back: back) {
                    NEmptyState(
                        L("Esta captura não está mais aqui", "This capture is no longer here"), symbol: "photo.on.rectangle.angled",
                        actionTitle: L("Ver capturas", "See captures"), action: goBack
                    )
                }
            }
        }
        .task {
            guard case .searching = content else { return }
            var item = history.items.first { $0.id == id }
            if item == nil, let items = try? await services.captures.captures(limit: CaptureHistoryModel.limit) {
                item = items.first { $0.id == id }
                // Erased in the settings: changes that nothing can show would keep the app from quitting.
                if item == nil { history.drafts.remove(id) }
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
        let preview = history.thumbnails.ready(item, side: CaptureTile.side)
        switch item.kind {
        case .recording:
            let model = RecordingDetailModel(item: item, services: services, notch: notch, preview: preview)
            model.onDone = { [history] in finish(L("Corte salvo", "Cut saved"), in: history) }
            model.onClose = goBack
            return .video(model)
        case .screenshot:
            let model = AnnotationEditorModel(item: item, services: services, settings: settings, notch: notch, preview: preview)
            model.onClose = goBack
            model.onDone = { [history] in finish(L("Copiada e salva", "Copied and saved"), in: history) }
            return .image(model)
        }
    }

    private var back: NBack { NBack(L("Capturas", "Captures"), action: goBack) }

    private func goBack() { notch.send(.open(.captures(capture: nil))) }

    private func finish(_ message: String, in history: CaptureHistoryModel) {
        // Closed in this very moment. It must not open again by itself.
        guard notch.state.isExpanded else { return }
        history.toast = NToastItem(message, symbol: "checkmark", duration: 2.5)
        goBack()
        notch.returnKeyboard()
    }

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
