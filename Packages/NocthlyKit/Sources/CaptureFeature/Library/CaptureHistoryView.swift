import AppKit
import NocthlyCapture
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The library: every capture as a picture, newest first.
struct CaptureHistoryView: View {
    @Bindable var model: CaptureHistoryModel
    let services: AppServices
    let notch: NotchModel
    let settings: SettingsStore
    @State private var isSearchFocused = false
    @FocusState private var isGridFocused: Bool
    @Environment(CaptureFlow.self) private var flow: CaptureFlow?
    @Environment(\.nHasKeyboard) private var hasKeyboard

    var body: some View {
        NScreen(notch, title: model.filter == .all ? L("Capturas", "Captures") : model.filter.title, back: back) {
            CaptureHeader(model: model, isSearchFocused: $isSearchFocused, onStart: start, onStop: stop, menu: menu)
        } content: {
            content
                .overlay(alignment: .bottom) { PickedBar(model: model).padding(.bottom, NTheme.Space.l) }
        }
        .nToast($model.toast)
        .nConfirm(
            isPresented: $model.isAskingToDelete, title: deleteTitle,
            message: L("Sai do seu Mac. Não dá para desfazer.", "It is deleted from your Mac. This cannot be undone."),
            confirmTitle: L("Apagar", "Delete"), isDestructive: true
        ) {
            let items = model.deleting
            model.deleting = []
            Task { await model.deleteFiles(of: items) }
        }
        .nConfirm(
            isPresented: $model.isAskingToPickFolder,
            title: L("Abrir a janela de arquivos?", "Open the file window?"),
            message: L("Ela é do macOS e aparece se você estiver compartilhando a tela.", "It belongs to macOS and shows if you are sharing your screen."),
            confirmTitle: L("Abrir", "Open")
        ) {
            model.isAskingToPickFolder = false
            Task { await model.pickFolder() }
        }
        .onChange(of: model.isAskingToDelete) { _, isAsking in if !isAsking { isGridFocused = true } }
        .onAppear { notch.fitPanel(height: height) }
        .onChange(of: height) { notch.fitPanel(height: height) }
    }

    private var deleteTitle: String {
        model.deleting.count > 1 ? L("Apagar \(model.deleting.count) arquivos?", "Delete \(model.deleting.count) files?")
            : L("Apagar o arquivo?", "Delete the file?")
    }

    // MARK: Header

    /// Only the images or only the videos is a place one comes back from.
    private var back: NBack? {
        model.filter == .all ? nil : NBack(L("Capturas", "Captures")) { [model] in model.filter = .all }
    }

    private var menu: [NMenuItem] {
        CaptureHistoryModel.Filter.allCases.map { filter in
            NMenuItem(filter.title, symbol: filter.symbol, isSelected: model.filter == filter) { model.filter = filter }
        } + [
            .separator,
            NMenuItem(L("Abrir a pasta", "Open the folder"), symbol: "folder") { model.openFolder(of: settings.settings) },
            NMenuItem(L("Ajustes", "Settings"), symbol: "slider.horizontal.3") { notch.send(.open(.settings(.capture))) },
        ]
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .loading: LateSpinner(label: L("Carregando as capturas", "Loading the captures"))
        case .failed(let message):
            NEmptyState(
                L("Não deu para abrir as capturas", "The captures could not be opened"), message: message,
                symbol: "exclamationmark.triangle", actionTitle: L("Tentar de novo", "Try again")
            ) { Task { await model.retry() } }
        case .loaded where model.items.isEmpty && model.needsPermission: CapturePermission(model: model, isAlone: true)
        case .loaded where model.items.isEmpty: CaptureWays { start(CaptureStart(.screenshot, $0)) }
        case .loaded where model.days.isEmpty: nothingFound
        case .loaded:
            VStack(spacing: 0) {
                if model.needsPermission {
                    CapturePermission(model: model, isAlone: false).padding(.horizontal, NTheme.Space.inset).padding(.top, NTheme.Space.xs)
                }
                mosaic
            }
        }
    }

    @ViewBuilder private var nothingFound: some View {
        if model.isSearching {
            NEmptyState(
                L("Nada com “\(model.query)”", "Nothing with “\(model.query)”"), symbol: "text.magnifyingglass",
                actionTitle: L("Limpar busca", "Clear search")
            ) { model.query = "" }
        } else {
            NEmptyState(
                model.filter == .videos ? L("Nenhum vídeo ainda", "No videos yet") : L("Nenhuma imagem ainda", "No images yet"),
                symbol: model.filter.symbol, actionTitle: L("Mostrar tudo", "Show all")
            ) { model.filter = .all }
        }
    }

    private static let captionHeight: CGFloat = 20
    private static func captionTop(isFirst: Bool) -> CGFloat { isFirst ? NTheme.Space.s : NTheme.Space.m }

    /// As tall as what there is to see, with room for a menu.
    private var height: CGFloat? {
        guard model.phase == .loaded else { return nil }
        if model.items.isEmpty { return model.needsPermission ? 230 : 250 }
        guard !model.days.isEmpty else { return nil }
        let usual = NotchLayout.size(for: .captures(capture: nil)).height
        var height = notch.notchSize.height + NTheme.Space.xs + NTheme.Space.xl + (model.needsPermission ? 40 : 0)
        for (index, day) in model.days.enumerated() {
            height += Self.captionTop(isFirst: index == 0) + Self.captionHeight + Mosaic.spacing
            for row in day.rows { height += row.height + Mosaic.spacing }
            if height >= usual { return nil }
        }
        return max(height, 300)
    }

    private var mosaic: some View {
        ScrollViewReader { proxy in
            NScroll {
                LazyVStack(alignment: .leading, spacing: Mosaic.spacing) {
                    ForEach(model.days) { day in
                        Text(CaptureText.day(day.id)).nText(.caption, NTheme.textSecondary)
                            .frame(height: Self.captionHeight)
                            .padding(.top, Self.captionTop(isFirst: day.id == model.days.first?.id))
                            .accessibilityAddTraits(.isHeader)
                        ForEach(day.rows) { row in
                            HStack(spacing: Mosaic.spacing) { ForEach(row.tiles) { tile($0, height: row.height) } }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, NTheme.Space.inset)
                .padding(.bottom, model.isPicking ? 64 : NTheme.Space.xl)
                .background { Color.clear.contentShape(Rectangle()).onTapGesture { rest() } }
            }
            .onChange(of: model.selectedID) { _, id in
                guard let id, isGridFocused, hasKeyboard, let row = row(of: id) else { return }
                proxy.scrollTo(row)
            }
        }
        .focusable()
        .focused($isGridFocused)
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat]) { press in handle(press) }
        .onAppear { isGridFocused = true }
        .accessibilityLabel(L("Capturas", "Captures"))
    }

    private func tile(_ tile: CaptureHistoryModel.Tile, height: CGFloat) -> some View {
        CaptureTile(
            item: tile.item, size: CGSize(width: tile.width, height: height), model: model,
            isCurrent: isGridFocused && hasKeyboard && model.selectedID == tile.id,
            onOpen: { open(tile.item) }, onOpenWindow: windowOpener(tile.item)
        )
    }

    private func row(of id: UUID) -> UUID? {
        for day in model.days { if let row = day.rows.first(where: { $0.tiles.contains { $0.id == id } }) { return row.id } }
        return nil
    }

    // MARK: Actions

    /// A click on nothing ends what was going on.
    private func rest() {
        model.endPicking()
        if model.query.isEmpty { isSearchFocused = false }
    }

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

    private func start(_ start: CaptureStart) {
        switch (start, flow) {
        case (.area, let flow?): flow.beginScreenshot(.area)
        case (.window, let flow?): flow.beginScreenshot(.window)
        case (.screen, let flow?): flow.beginScreenshot(.screen)
        case (.record, let flow?): flow.beginRecording()
        case (.record, nil): services.system.beginRecording()
        case (_, nil): services.system.beginScreenshot()
        }
    }

    private func stop() { if let flow { flow.stopRecording() } else { Task { await model.stopRecording() } } }

    private func handle(_ press: KeyPress) -> KeyPress.Result {
        guard !model.isAskingToDelete, !model.isAskingToPickFolder else { return .ignored }
        if press.modifiers.contains(.command) {
            switch press.key {
            case "a": model.pickAll()
            case "c": Task { await copy() }
            case .delete, "\u{7F}":
                let items = chosen
                guard !items.isEmpty else { return .ignored }
                model.deleting = items
            default: return .ignored
            }
            return .handled
        }
        let extends = press.modifiers.contains(.shift)
        switch press.key {
        case .leftArrow: model.move(.left, extending: extends)
        case .rightArrow: model.move(.right, extending: extends)
        case .downArrow: model.move(.down, extending: extends)
        case .upArrow: model.move(.up, extending: extends)
        case .return, .space:
            guard let item = model.selected else { return .ignored }
            open(item)
        case .delete, "\u{7F}":
            if model.isPicking {
                model.deleting = model.pickedItems
            } else if let item = model.selected {
                Task { await model.remove(item) }
            } else { return .ignored }
        case "/": isSearchFocused = true
        case .escape where model.isPicking: model.endPicking()
        case .escape where model.isSearching: model.query = ""
        default: return .ignored
        }
        return .handled
    }

    private var chosen: [CaptureItem] { model.isPicking ? model.pickedItems : model.selected.map { [$0] } ?? [] }

    private func copy() async {
        if model.isPicking { await model.copyPicked() } else if let item = model.selected { await model.copy(item) }
    }
}
