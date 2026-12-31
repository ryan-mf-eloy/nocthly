import NocthlyCore
import NocthlyDesign
import SwiftUI

/// How to capture, the search and the rest. The way used last comes first, and the search takes the room of the
/// others while it is open.
struct CaptureHeader: View {
    @Bindable var model: CaptureHistoryModel
    @Binding var isSearchFocused: Bool
    let onStart: @MainActor (CaptureStart) -> Void
    let onStop: @MainActor () -> Void
    let menu: [NMenuItem]
    @Environment(\.nHasKeyboard) private var hasKeyboard
    @Environment(\.nReturnKeyboard) private var returnKeyboard

    var body: some View {
        HStack(spacing: NTheme.Space.xs) {
            if !isSearching { ways.transition(.opacity.combined(with: .offset(x: -12))) }
            if canSearch {
                NSearchField(L("Texto nas imagens", "Text in the pictures"), text: $model.query, collapses: true, isFocused: $isSearchFocused)
            }
            if !isSearching {
                NMenu(icon: "ellipsis", label: L("Mais opções", "More options"), items: menu, width: 200).transition(.opacity)
            } else if model.query.isEmpty {
                NIconButton("xmark", label: L("Fechar a busca", "Close the search")) {
                    isSearchFocused = false
                    returnKeyboard()
                }
                .transition(.opacity)
            }
        }
        .nAnimation(.control, value: isSearching)
        .nAnimation(.control, value: model.starts)
        .nAnimation(.control, value: model.recording)
    }

    private var isSearching: Bool { (isSearchFocused && hasKeyboard) || !model.query.isEmpty }
    private var canSearch: Bool { !model.items.isEmpty }

    @ViewBuilder private var ways: some View {
        switch model.recording {
        case .idle:
            ForEach(model.starts, id: \.self) { start in
                NIconButton(start.symbol, label: start.title, kind: start == model.starts.first ? .surface : .ghost) { onStart(start) }
            }
        case .recording(let start): StopPill(startedAt: start, action: onStop)
        case .finishing:
            NSpinner(size: 14).frame(width: NTheme.minimumTarget, height: NTheme.minimumTarget)
                .accessibilityLabel(L("Salvando a gravação", "Saving the recording"))
        }
    }
}

private struct StopPill: View {
    let startedAt: Date
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 2, style: .continuous).fill(NTheme.textPrimary).frame(width: 8, height: 8)
                Text(timerInterval: CaptureText.elapsed(since: startedAt), countsDown: false)
                    .font(NTheme.Fonts.number(12)).foregroundStyle(NTheme.textPrimary)
            }
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(Color.recording, in: Capsule())
            .frame(minHeight: NTheme.minimumTarget)
            .contentShape(Capsule())
        }
        .buttonStyle(FadingPress())
        .fixedSize()
        .accessibilityLabel(L("Parar gravação", "Stop recording"))
    }
}

/// What can be done to the captures chosen together.
struct PickedBar: View {
    let model: CaptureHistoryModel

    var body: some View {
        ZStack {
            if model.isPicking {
                HStack(spacing: 2) {
                    Text("\(model.picked.count)")
                        .font(NTheme.Fonts.number(13)).foregroundStyle(NTheme.textPrimary)
                        .contentTransition(.numericText(value: Double(model.picked.count)))
                        .frame(minWidth: 30)
                        .accessibilityLabel(L("\(model.picked.count) selecionadas", "\(model.picked.count) selected"))
                    NIconButton("doc.on.doc", label: L("Copiar", "Copy")) { Task { await model.copyPicked() } }
                    NIconButton("square.and.arrow.down", label: L("Salvar em outra pasta", "Save to another folder")) {
                        Task { await model.savePicked() }
                    }
                    NIconButton("trash", label: L("Apagar", "Delete")) { model.deleting = model.pickedItems }
                    NDivider(isVertical: true).frame(height: 16).padding(.horizontal, 4)
                    NIconButton("xmark", label: L("Terminar a seleção", "End the selection")) { model.endPicking() }
                }
                .padding(4)
                .floatingSurface(cornerRadius: 18)
                .shadow(color: .black.opacity(0.5), radius: 16, y: 6)
                .transition(.floating.combined(with: .offset(y: 12)))
            }
        }
        .nAnimation(.control, value: model.isPicking)
        .nAnimation(.control, value: model.picked.count)
    }
}

/// Nothing captured yet: the ways to begin.
struct CaptureWays: View {
    let onChoose: @MainActor (CaptureMode) -> Void
    @Environment(\.captureKeys) private var keys

    var body: some View {
        HStack(spacing: NTheme.Space.l) {
            ForEach(Array(CaptureMode.allCases.enumerated()), id: \.element) { index, mode in
                Way(mode: mode, keys: mode == .area ? keys.area : nil) { onChoose(mode) }.staggeredAppear(index: index)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, NTheme.Space.xl)
    }

    private struct Way: View {
        let mode: CaptureMode
        let keys: String?
        let action: @MainActor () -> Void
        @State private var isHovered = false

        var body: some View {
            Button(action: action) {
                VStack(spacing: NTheme.Space.m) {
                    Image(systemName: mode.symbol).font(NTheme.Fonts.symbol(34, weight: .ultraLight))
                        .foregroundStyle(isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                        .frame(height: 42)
                    VStack(spacing: 3) {
                        Text(mode.title).nText(.label, NTheme.textPrimary)
                        // The line stays for those without one, so that the names line up.
                        Text(keys ?? " ").nText(.caption, NTheme.textTertiary)
                    }
                }
                .frame(width: 132, height: 124)
                .background(NTheme.textPrimary.opacity(isHovered ? 0.06 : 0), in: RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(FadingPress())
            .onHover { isHovered = $0 }
            .animation(NMotion.hover, value: isHovered)
            .accessibilityLabel(L("Capturar: \(mode.title)", "Capture: \(mode.title)"))
        }
    }
}

/// The one thing missing before anything can be captured.
struct CapturePermission: View {
    let model: CaptureHistoryModel
    /// In place of the captures, or in a line above them.
    let isAlone: Bool
    @State private var isWaiting = false

    var body: some View {
        Group {
            if isAlone {
                VStack(spacing: NTheme.Space.l) {
                    Image(systemName: "record.circle").font(NTheme.Fonts.symbol(34, weight: .ultraLight))
                        .foregroundStyle(NTheme.textSecondary).accessibilityHidden(true)
                    Text(text).nText(.heading, NTheme.textPrimary)
                    button(.primary, .regular)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, NTheme.Space.l)
            } else {
                HStack(spacing: NTheme.Space.s) {
                    NStatusDot(NTheme.warning, label: L("Atenção", "Attention"))
                    Text(text).nText(.body, NTheme.textPrimary)
                    Spacer(minLength: 0)
                    button(.secondary, .small)
                }
                .frame(height: NTheme.Space.row)
            }
        }
        .task(id: isWaiting) {
            guard isWaiting else { return }
            await model.waitForPermission()
        }
    }

    private var text: String { L("Libere a Gravação de Tela para capturar", "Allow Screen Recording to capture") }

    private func button(_ kind: NButton.Kind, _ size: NButton.Size) -> some View {
        NButton(L("Liberar", "Allow"), kind: kind, size: size) {
            Task {
                await model.requestPermission()
                isWaiting = model.needsPermission
            }
        }
    }
}

/// Says that something is on its way, but only when it takes long enough to wonder.
struct LateSpinner: View {
    let label: String
    @State private var isShown = false

    var body: some View {
        NSpinner(size: 18)
            .opacity(isShown ? 1 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel(label)
            .task {
                try? await Task.sleep(for: .milliseconds(300))
                withAnimation(NMotion.fade) { isShown = true }
            }
    }
}
