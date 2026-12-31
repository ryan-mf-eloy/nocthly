import NocthlyCore
import NocthlyDesign
import SwiftUI

/// One line that asks, finds and takes notes. Below it, what is next and the last things that were touched or, while
/// something is typed, what was found.
public struct HomeRootView: View {
    @State private var model: HomeModel
    @State private var toast: NToastItem?
    @State private var contentHeight: CGFloat = 0
    /// Of the list of projects, while it is open.
    @State private var listHeight: CGFloat = 0
    private let askShortcut: String

    /// - Parameter askShortcut: the keys that bring the caret here from any app, e.g. "⌃⌥P". Empty when there are none.
    public init(services: AppServices, notch: NotchModel, settings: SettingsStore, askShortcut: String = "") {
        self.init(
            model: HomeModel(services: services, notch: notch, settings: settings, dictation: HomeVoice.shared(services, settings: settings)), askShortcut: askShortcut
        )
    }

    init(model: HomeModel, askShortcut: String = "") {
        _model = State(initialValue: model)
        self.askShortcut = askShortcut
    }

    public var body: some View {
        NScreen(model.notch) {
            HomeActions(model: model, onFailure: report)
        } accessory: {
            HomePlace(model: model) { listHeight = $0 }
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                AskLine(model: model, shortcut: askShortcut, onFailure: report)
                if NDictationNote.isNeeded(for: model.dictation) {
                    NDictationNote(model.dictation, in: model.services, notch: model.notch).transition(.opacity)
                }
                if model.isTyping {
                    ResultList(model: model, onFailure: report)
                        .padding(.top, NTheme.Space.s)
                        .transition(.opacity)
                } else {
                    HStack(alignment: .top, spacing: 28) {
                        FocusView(model: model)
                        RecentList(model: model).frame(width: 272, alignment: .leading)
                    }
                    .frame(height: 96, alignment: .top)
                    .padding(.top, NTheme.Space.m + 2)
                    .transition(.opacity)
                    PlayingLine(media: model.services.media) { model.open(.player) }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            .padding(.horizontal, NTheme.Space.inset)
            .padding(.top, NTheme.Space.s - 2)
            .frame(maxHeight: .infinity, alignment: .top)
            .nAnimation(.control, value: model.isTyping)
            .nAnimation(.control, value: NDictationNote.isNeeded(for: model.dictation))
        }
        .nFileDrop { model.ask(withFiles: $0) }
        .nToast($toast)
        .onChange(of: contentHeight) { fit() }
        .onChange(of: listHeight) { fit() }
        .task { await model.run() }
        .onChange(of: model.projectID) { Task { await model.followProject() } }
        .task(id: model.query) {
            // A word is written faster than this.
            if !model.results.isEmpty || model.isTyping { try? await Task.sleep(for: .milliseconds(90)) }
            if !Task.isCancelled { await model.search() }
        }
        .task(id: model.isTyping) { if model.isTyping { await model.findAnswerer() } }
    }

    /// The panel is as tall as what it holds.
    private func fit() {
        let header = max(model.notch.notchSize.height, 30) + NTheme.Space.xs
        let content = NTheme.Space.s - 2 + contentHeight + NTheme.Space.xl
        let list = listHeight == 0 ? 0 : listHeight + 2 * NTheme.Space.m
        let height = header + max(content, min(list, 380))
        model.notch.fitPanel(height: height > NotchLayout.size(for: .home).height ? height : nil)
    }

    private func report(_ error: any Error) {
        toast = NToastItem(error.localizedDescription, symbol: "exclamationmark.triangle")
    }
}

/// The day and the project in use. A long name takes the room of the day, which any clock tells.
private struct HomePlace: View {
    let model: HomeModel
    let onRoom: @MainActor (CGFloat) -> Void

    var body: some View {
        let time = HomeTime(now: model.now())
        HStack(spacing: NTheme.Space.s) {
            ViewThatFits(in: .horizontal) {
                day(time.today)
                day(time.shortToday)
                Color.clear.frame(width: 0, height: 1)
            }
            NProjectSwitcher(model.desk, notch: model.notch, onRoom: onRoom).layoutPriority(1)
        }
        .nAnimation(.control, value: model.desk.hasProjects)
        .nAnimation(.control, value: model.projectID)
    }

    private func day(_ text: String) -> some View {
        Text(text).nText(.caption, NTheme.textSecondary).lineLimit(1).padding(.leading, 6)
    }
}

/// New note, screenshot and recording, always in the same place.
private struct HomeActions: View {
    let model: HomeModel
    let onFailure: @MainActor (any Error) -> Void

    var body: some View {
        let isRecording = model.recordingSince != nil
        NIconButton("square.and.pencil", label: L("Nova nota", "New note")) {
            Task { do { try await model.createNote() } catch { onFailure(error) } }
        }
        NIconButton("viewfinder", label: L("Capturar a tela", "Take a screenshot")) { model.beginScreenshot() }
        // While the recording is what the screen is about, its button to stop is there.
        if !isRecording || model.live != nil || model.approval != nil {
            NIconButton(
                isRecording ? "stop.circle" : "record.circle",
                label: isRecording ? L("Parar a gravação", "Stop recording") : L("Gravar a tela", "Record the screen"),
                isLoading: model.isStoppingRecording
            ) { if isRecording { model.stopRecording() } else { model.beginRecording() } }
        }
        NProjectStart(model.desk, notch: model.notch)
    }
}
