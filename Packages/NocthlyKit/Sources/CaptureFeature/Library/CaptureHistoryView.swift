import AppKit
import NocthlyCapture
import NocthlyCore
import NocthlyDesign
import SwiftUI

struct CaptureHistoryView: View {
    @Bindable var model: CaptureHistoryModel
    let services: AppServices
    let notch: NotchModel
    let settings: SettingsStore
    @State private var isSearchFocused = false
    @FocusState private var isGridFocused: Bool
    @Environment(CaptureFlow.self) private var flow: CaptureFlow?

    var body: some View {
        VStack(spacing: NTheme.Space.m) {
            header
            VStack(spacing: NTheme.Space.m) {
                bar
                if model.needsPermission { permission }
            }
            .padding(.horizontal, NTheme.Space.xl)
            content
        }
        .nToast($model.toast)
        .nConfirm(
            isPresented: $model.isAskingToDelete,
            title: L("Apagar o arquivo?", "Delete the file?"),
            message: L("Ele sai do histórico e do seu Mac. Não dá para desfazer.", "It leaves the history and your Mac. This cannot be undone."),
            confirmTitle: L("Apagar", "Delete"), isDestructive: true
        ) {
            guard let item = model.deleting else { return }
            model.deleting = nil
            Task { await model.deleteFile(of: item) }
        }
        .onChange(of: model.deleting) { _, item in if item == nil { isGridFocused = true } }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 2) {
            Text(L("Capturas", "Captures")).font(NTheme.Fonts.title).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 200)
            NIconButton("folder", label: L("Abrir a pasta das capturas", "Open the captures folder")) {
                model.openFolder(of: settings.settings.capture)
            }
            NIconButton("gearshape", label: L("Ajustes de captura", "Capture settings")) { notch.send(.open(.settings(.capture))) }
        }
        .padding(.leading, NTheme.Space.xl)
        .padding(.trailing, NTheme.Space.l)
        .frame(height: max(notch.notchSize.height, 32))
    }

    private var bar: some View {
        HStack(spacing: NTheme.Space.s) {
            NSegmented(
                CaptureHistoryModel.Filter.allCases.map { NOption($0, $0.title) }, selection: $model.filter,
                label: L("Mostrar", "Show")
            )
            .fixedSize()
            NSearchField(L("Buscar no texto", "Search the text"), text: $model.query, isFocused: $isSearchFocused) { step in
                guard step > 0 else { return }
                if model.selectedID == nil { model.move(.down) }
                isSearchFocused = false
                isGridFocused = true
            }
            recordButton.fixedSize()
            NButton(L("Capturar", "Capture"), symbol: "camera.viewfinder", kind: .primary) { capture() }.fixedSize()
        }
    }

    @ViewBuilder private var recordButton: some View {
        switch model.recording {
        case .idle:
            NButton(L("Gravar", "Record"), symbol: "video") { record() }
        case .recording(let start):
            Button { stop() } label: {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(.white).frame(width: 9, height: 9)
                    Text(timerInterval: CaptureText.elapsed(since: start), countsDown: false).font(NTheme.Fonts.number(13)).foregroundStyle(.white)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 32)
                .background(Color.recording, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(FadingPress())
            .accessibilityLabel(L("Parar gravação", "Stop recording"))
        case .finishing:
            NButton(L("Salvando", "Saving"), isLoading: true) {}
        }
    }

    private var permission: some View {
        NBanner(
            L("Falta liberar a Gravação de Tela", "Screen Recording is not allowed yet"),
            message: L("O macOS só deixa capturar depois disso.", "macOS needs it to capture anything."),
            kind: .warning, actionTitle: L("Abrir Ajustes", "Open Settings")
        ) { Task { await model.requestPermission() } }
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .loading: CaptureGridPlaceholder()
        case .failed(let message):
            NEmptyState(
                L("Não deu para abrir o histórico", "The history could not be opened"), message: message,
                symbol: "exclamationmark.triangle", actionTitle: L("Tentar de novo", "Try again")
            ) { Task { await model.retry() } }
        case .loaded where model.items.isEmpty:
            NEmptyState(
                L("Nada capturado ainda", "Nothing captured yet"),
                message: L("Capture uma área, uma janela ou a tela toda. Tudo aparece aqui, pronto para anotar.",
                           "Capture an area, a window or the whole screen. Everything shows up here, ready to mark up."),
                symbol: "camera.viewfinder"
            )
        case .loaded where model.days.isEmpty: nothingFound
        case .loaded: grid
        }
    }

    @ViewBuilder private var nothingFound: some View {
        if model.isSearching {
            NEmptyState(
                L("Nada com “\(model.query)”", "Nothing with “\(model.query)”"),
                message: L("A busca olha o texto que aparece nas imagens.", "Search looks at the text inside your images."),
                symbol: "text.magnifyingglass", actionTitle: L("Limpar busca", "Clear search")
            ) { model.query = "" }
        } else if model.filter == .videos {
            NEmptyState(L("Nenhum vídeo ainda", "No videos yet"), symbol: "video")
        } else {
            NEmptyState(L("Nenhuma imagem ainda", "No images yet"), symbol: "photo")
        }
    }

    private var grid: some View {
        ScrollViewReader { proxy in
            NScroll {
                LazyVStack(alignment: .leading, spacing: NTheme.Space.l) {
                    ForEach(model.days) { day in
                        VStack(alignment: .leading, spacing: NTheme.Space.s) {
                            NSectionHeader(CaptureText.day(day.id))
                            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: NTheme.Space.m) {
                                ForEach(day.items) { item in cell(item).id(item.id) }
                            }
                        }
                    }
                }
                .padding(.horizontal, NTheme.Space.xl)
                .padding(.bottom, NTheme.Space.xl)
            }
            .onChange(of: model.selectedID) { _, id in if let id, isGridFocused { proxy.scrollTo(id) } }
        }
        .focusable()
        .focused($isGridFocused)
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat]) { press in handle(press) }
        .onAppear { isGridFocused = true }
        .accessibilityLabel(L("Histórico de capturas", "Capture history"))
    }

    private static let columns = Array(
        repeating: GridItem(.flexible(), spacing: NTheme.Space.m, alignment: .top), count: CaptureHistoryModel.columns
    )

    private func cell(_ item: CaptureItem) -> some View {
        CaptureCell(
            item: item, model: model, isSelected: isGridFocused && model.selectedID == item.id,
            onOpen: { open(item) }, onOpenWindow: windowOpener(item)
        )
    }

    // MARK: Actions

    private func open(_ item: CaptureItem) {
        model.selectedID = item.id
        notch.send(.open(.captures(capture: item.id)))
    }

    private func windowOpener(_ item: CaptureItem) -> (@MainActor () -> Void)? {
        guard let flow, item.kind == .screenshot else { return nil }
        return {
            notch.send(.close)
            flow.openEditor(for: item)
        }
    }

    private func capture() { if let flow { flow.beginScreenshot() } else { services.system.beginScreenshot() } }
    private func record() { if let flow { flow.beginRecording() } else { services.system.beginRecording() } }
    private func stop() { if let flow { flow.stopRecording() } else { Task { await model.stopRecording() } } }

    private func handle(_ press: KeyPress) -> KeyPress.Result {
        guard model.deleting == nil else { return .ignored }
        if press.modifiers == .command {
            guard let item = model.selected else { return .ignored }
            switch press.key {
            case "c": Task { await model.copy(item) }
            case .delete, "\u{7F}": model.deleting = item
            default: return .ignored
            }
            return .handled
        }
        switch press.key {
        case .leftArrow: model.move(.left)
        case .rightArrow: model.move(.right)
        case .downArrow: model.move(.down)
        case .upArrow: model.move(.up)
        case .return, .space:
            guard let item = model.selected else { return .ignored }
            open(item)
        case .delete, "\u{7F}":
            guard let item = model.selected else { return .ignored }
            Task { await model.remove(item) }
        case "/": isSearchFocused = true
        case .escape where model.isSearching: model.query = ""
        default: return .ignored
        }
        return .handled
    }
}
