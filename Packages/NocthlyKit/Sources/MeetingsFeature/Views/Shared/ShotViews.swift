import NocthlyCore
import NocthlyDesign
import SwiftUI

extension MeetingShot {
    /// The name comes from the database, so it is not allowed to leave the folder.
    func url(in folder: URL?) -> URL? {
        folder?.appending(path: URL(fileURLWithPath: fileName).lastPathComponent)
    }
}

/// An image of the screen inside the transcript or the timeline.
struct ShotThumbnail: View {
    let shot: MeetingShot
    let folder: URL?
    var width: CGFloat = 176
    let action: @MainActor () -> Void

    var body: some View {
        QuietButton(cornerRadius: NTheme.Radius.control, action: action) { isHovered in
            AsyncRemoteImage(url: shot.url(in: folder), maximumSide: width)
                .frame(width: width, height: (width * 0.6).rounded())
                .clipShape(RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous)
                        .strokeBorder(NTheme.textPrimary.opacity(isHovered ? 0.4 : 0.13))
                }
        }
        .accessibilityLabel(L("Imagem da tela em \(MeetingText.stamp(shot.time))", "Screen image at \(MeetingText.stamp(shot.time))"))
    }
}

/// One image over the whole panel. Arrows change it and Esc closes it.
struct ShotViewer: View {
    let shots: [MeetingShot]
    let folder: URL?
    @Binding var selection: UUID?
    let system: any SystemActions
    let onMoment: @MainActor (TimeInterval) -> Void
    @FocusState private var isFocused: Bool

    private var index: Int? { shots.firstIndex { $0.id == selection } }

    var body: some View {
        if let index {
            let shot = shots[index]
            VStack(spacing: NTheme.Space.m) {
                AsyncRemoteImage(url: shot.url(in: folder), maximumSide: 720, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(shot.id)
                    .accessibilityLabel(shot.recognizedText.isEmpty ? L("Imagem da tela", "Screen image") : shot.recognizedText)
                bar(for: shot, at: index)
            }
            // Below the camera housing.
            .padding(.top, NTheme.Space.xxxl + NTheme.Space.xs)
            .background(NTheme.panel)
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.leftArrow, .rightArrow, .escape], phases: .down) { press in
                switch press.key {
                case .escape: selection = nil
                case .leftArrow: move(by: -1)
                default: move(by: 1)
                }
                return .handled
            }
            .onExitCommand { selection = nil }
            .task { isFocused = true }
            .transition(.opacity)
        }
    }

    private func bar(for shot: MeetingShot, at index: Int) -> some View {
        HStack(spacing: NTheme.Space.s) {
            MinuteButton(time: shot.time) {
                selection = nil
                onMoment(shot.time)
            }
            Text(L("\(index + 1) de \(shots.count)", "\(index + 1) of \(shots.count)"))
                .font(NTheme.Fonts.number(11, weight: .regular)).foregroundStyle(NTheme.textSecondary)
            Spacer(minLength: 0)
            NIconButton("chevron.left", label: L("Imagem anterior", "Previous image")) { move(by: -1) }.disabled(index == 0)
            NIconButton("chevron.right", label: L("Próxima imagem", "Next image")) { move(by: 1) }.disabled(index == shots.count - 1)
            NIconButton("doc.on.doc", label: L("Copiar imagem", "Copy image")) { copy(shot) }
            NIconButton("folder", label: L("Mostrar no Finder", "Show in Finder")) {
                if let url = shot.url(in: folder) { system.revealInFinder(url) }
            }
            NButton(L("Fechar", "Close"), size: .small) { selection = nil }
        }
    }

    private func move(by step: Int) {
        guard let index, shots.indices.contains(index + step) else { return }
        selection = shots[index + step].id
    }

    private func copy(_ shot: MeetingShot) {
        guard let url = shot.url(in: folder) else { return }
        Task {
            guard let data = await ShotFile.read(url) else { return }
            system.copyImageToClipboard(data)
        }
    }
}

nonisolated enum ShotFile {
    /// Away from the main actor: these images have a few megabytes.
    @concurrent
    static func read(_ url: URL) async -> Data? { try? Data(contentsOf: url) }
}
