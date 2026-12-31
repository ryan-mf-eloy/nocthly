import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The picture itself, cut to the shape of a screen.
private struct ShotPicture: View {
    let shot: MeetingShot
    let folder: URL?
    let width: CGFloat
    var radius = NTheme.Radius.control

    var body: some View {
        AsyncRemoteImage(url: shot.url(in: folder), maximumSide: width)
            .frame(width: width, height: (width * 0.58).rounded())
            .clipShape(shape)
            // A dark slide would have no edge on the panel.
            .overlay { shape.strokeBorder(NTheme.line, lineWidth: NTheme.hairline) }
            .accessibilityHidden(true)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
}

/// An image where it was shown. A click makes it large; the pointer over it brings what takes it away.
struct ShotThumbnail: View {
    let shot: MeetingShot
    let shots: ShotsModel
    var width: CGFloat = 200
    @State private var isHovered = false

    var body: some View {
        QuietButton(cornerRadius: NTheme.Radius.control) { shots.show(shot.id) } label: { _ in
            ShotPicture(shot: shot, folder: shots.folder, width: width)
        }
        .overlay(alignment: .topTrailing) {
            if isHovered { RemoveMark { shots.remove(shot.id) }.transition(.opacity.combined(with: .scale(scale: 0.7))) }
        }
        .onHover { isHovered = $0 }
        .nAnimation(.press, value: isHovered)
        .accessibilityLabel(L("Imagem da tela em \(MeetingText.stamp(shot.time))", "Screen image at \(MeetingText.stamp(shot.time))"))
        .accessibilityAction(named: L("Apagar imagem", "Delete image")) { shots.remove(shot.id) }
    }
}

private struct RemoveMark: View {
    let action: @MainActor () -> Void

    var body: some View {
        QuietButton(cornerRadius: NTheme.minimumTarget / 2, action: action) { isHovered in
            Image(systemName: "xmark").font(NTheme.Fonts.symbol(9, weight: .bold)).foregroundStyle(NTheme.textPrimary)
                .frame(width: 20, height: 20)
                .background(NTheme.panel.opacity(isHovered ? 1 : 0.72), in: Circle())
                .frame(width: NTheme.minimumTarget, height: NTheme.minimumTarget)
        }
        .nTooltip(L("Apagar imagem", "Delete image"))
        .accessibilityLabel(L("Apagar imagem", "Delete image"))
    }
}

/// The last three images, one over the other. A new one lands on top. While the strip has them, the way back.
struct ShotStack: View {
    let shots: ShotsModel
    let namespace: Namespace.ID

    private static let angles: [Double] = [0, 11, -13]
    private static let places: [CGSize] = [.zero, CGSize(width: 7, height: -1), CGSize(width: -7, height: -1)]

    var body: some View {
        QuietButton(cornerRadius: NTheme.Radius.control) { if isUnfolded { shots.fold() } else { shots.unfold() } } label: { isHovered in
            ZStack {
                if isUnfolded {
                    Image(systemName: "chevron.down").font(NTheme.Fonts.symbol(11, weight: .medium))
                        .foregroundStyle(isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                        .transition(.opacity)
                } else {
                    ForEach(cards, id: \.shot.id) { card in
                        ShotPicture(shot: card.shot, folder: shots.folder, width: 70, radius: NTheme.Radius.small)
                            .overlay {
                                RoundedRectangle(cornerRadius: NTheme.Radius.small + 1, style: .continuous)
                                    .stroke(NTheme.panel, lineWidth: 1.5).padding(-1)
                            }
                            .matchedGeometryEffect(id: card.shot.id, in: namespace)
                            .rotationEffect(.degrees(Self.angles[card.depth] * (isHovered ? 1.25 : 1)))
                            .offset(Self.places[card.depth])
                            .zIndex(Double(-card.depth))
                            .transition(.offset(y: -26).combined(with: .scale(scale: 1.2)).combined(with: .opacity))
                    }
                }
            }
            .frame(width: isUnfolded ? NTheme.minimumTarget : 92, height: isUnfolded ? NTheme.minimumTarget : 54)
            .nAnimation(.route, value: cards.map(\.shot.id))
            .nAnimation(.press, value: isHovered)
        }
        .accessibilityLabel(L("Imagens da reunião", "Images of the meeting"))
        .accessibilityValue("\(shots.all.count)")
        .accessibilityHint(isUnfolded ? L("Recolhe as imagens", "Folds the images") : L("Mostra todas", "Shows all of them"))
    }

    private var isUnfolded: Bool { shots.place == .strip }

    private var cards: [(shot: MeetingShot, depth: Int)] {
        shots.all.suffix(3).reversed().enumerated().map { (shot: $0.element, depth: $0.offset) }
    }
}

/// All the images in the order they were shown, each with its minute.
struct ShotStrip: View {
    let shots: ShotsModel
    var width: CGFloat = 132
    var namespace: Namespace.ID?
    let onMoment: @MainActor (TimeInterval) -> Void

    var body: some View {
        NScroll(.horizontal) {
            HStack(alignment: .top, spacing: NTheme.Space.m) {
                ForEach(shots.all) { shot in
                    VStack(alignment: .leading, spacing: 0) {
                        ShotThumbnail(shot: shot, shots: shots, width: width).modifier(FliesFrom(id: shot.id, namespace: namespace))
                        HStack(spacing: NTheme.Space.s) {
                            MinuteButton(time: shot.time) { onMoment(shot.time) }
                            Text(caption(of: shot)).nText(.caption, NTheme.textSecondary).lineLimit(1)
                        }
                        .frame(width: width, alignment: .leading)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .padding(.horizontal, NTheme.Space.inset)
            .nAnimation(.route, value: shots.all.map(\.id))
        }
        .defaultScrollAnchor(namespace == nil ? .leading : .trailing, for: .initialOffset)
        .accessibilityLabel(L("Imagens da reunião", "Images of the meeting"))
    }

    /// The first line that was read in the picture is usually the title of the slide.
    private func caption(of shot: MeetingShot) -> String {
        shot.recognizedText.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
    }
}

private struct FliesFrom: ViewModifier {
    let id: UUID
    let namespace: Namespace.ID?

    func body(content: Content) -> some View {
        if let namespace { content.matchedGeometryEffect(id: id, in: namespace) } else { content }
    }
}

/// One image in the place of the page, with the way to the ones beside it.
struct ShotViewer: View {
    let shots: ShotsModel
    let onMoment: @MainActor (TimeInterval) -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        if let shot = shots.current, let position = shots.position {
            VStack(spacing: NTheme.Space.s) {
                AsyncRemoteImage(url: shot.url(in: shots.folder), maximumSide: 720, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(shot.id)
                    .transition(.opacity)
                    .contentShape(Rectangle())
                    .onTapGesture { shots.stepBack() }
                    .accessibilityLabel(shot.recognizedText.isEmpty ? L("Imagem da tela", "Screen image") : shot.recognizedText)
                    .accessibilityAction(named: L("Fechar", "Close")) { shots.stepBack() }
                bar(for: shot, at: position)
            }
            .padding(.horizontal, NTheme.Space.inset)
            .padding(.top, NTheme.Space.s)
            .padding(.bottom, NTheme.Space.m)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .nAnimation(.control, value: shot.id)
            .keyboardZone()
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.leftArrow, .rightArrow, .escape], phases: .down) { press in
                switch press.key {
                case .escape: shots.stepBack()
                case .leftArrow: shots.move(by: -1)
                default: shots.move(by: 1)
                }
                return .handled
            }
            .task { isFocused = true }
        }
    }

    private func bar(for shot: MeetingShot, at position: Int) -> some View {
        HStack(spacing: NTheme.Space.xs) {
            MinuteButton(time: shot.time) {
                shots.fold()
                onMoment(shot.time)
            }
            Spacer(minLength: 0)
            NIconButton("chevron.left", label: L("Imagem anterior", "Previous image")) { shots.move(by: -1) }.disabled(position == 0)
            Text("\(position + 1)/\(shots.all.count)").font(NTheme.Fonts.number(11, weight: .regular)).foregroundStyle(NTheme.textSecondary)
                .contentTransition(.numericText())
                .accessibilityLabel(L("\(position + 1) de \(shots.all.count)", "\(position + 1) of \(shots.all.count)"))
            NIconButton("chevron.right", label: L("Próxima imagem", "Next image")) { shots.move(by: 1) }
                .disabled(position == shots.all.count - 1)
            Spacer(minLength: 0)
            NIconButton("doc.on.doc", label: L("Copiar imagem", "Copy image")) { shots.copy(shot) }
            NIconButton("folder", label: L("Mostrar no Finder", "Show in Finder")) { shots.reveal(shot) }
            NIconButton("trash", label: L("Apagar imagem", "Delete image")) { shots.remove(shot.id) }
        }
    }
}
