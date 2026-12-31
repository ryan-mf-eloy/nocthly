import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The slash menu and the notes to link to, drawn over the text and never outside of it.
struct EditorPopupLayer: View {
    let model: EditorModel
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            if let popup = model.popup {
                let placement = PopupPlacement(size: EditorPopupList.size(for: popup), anchor: popup.anchor, bounds: proxy.size)
                EditorPopupList(popup: popup, model: model)
                    .frame(width: placement.frame.width, height: placement.frame.height)
                    .offset(x: placement.frame.minX, y: placement.frame.minY)
                    .transition(transition(isAbove: placement.isAbove))
            }
        }
        .animation(NMotion.control.animation(reduced: reduceMotion), value: model.popup?.kind)
        .animation(NMotion.control.animation(reduced: reduceMotion), value: model.popup?.items.count)
    }

    private func transition(isAbove: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97, anchor: isAbove ? .bottomLeading : .topLeading))
    }
}

/// Looks like every other menu. It is not an `NMenu` because the caret stays in the text, which goes on filtering it.
private struct EditorPopupList: View {
    let popup: EditorPopup
    let model: EditorModel

    private static let rowHeight: CGFloat = 32

    static func size(for popup: EditorPopup) -> CGSize {
        // Half a row at the end shows that there is more.
        let rows = popup.items.count > 7 ? 7.5 : CGFloat(popup.items.count)
        return CGSize(width: popup.kind == .slash ? 232 : width(for: popup.items), height: rows * rowHeight + PopupRow.listPadding * 2)
    }

    /// As wide as the longest name of a note with what is beside it, up to a limit.
    private static func width(for items: [EditorPopup.Item]) -> CGFloat {
        func width(of text: String, _ style: NTextStyle) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: NTypeface.platformFont(style.size)]).width.rounded(.up)
        }
        let longest = items.map { PopupRow.width(title: width(of: $0.title, .body), hint: $0.hint.map { width(of: $0, .caption) }) }.max() ?? 0
        return min(max(longest, 240), 380)
    }

    var body: some View {
        ScrollViewReader { reader in
            NScroll(fade: 12) {
                VStack(spacing: 0) {
                    ForEach(Array(popup.items.enumerated()), id: \.element.id) { index, item in
                        EditorPopupRow(item: item, isHighlighted: index == popup.highlighted, height: Self.rowHeight) {
                            model.engine?.choose(item)
                        } onHover: {
                            model.engine?.highlight(index)
                        }
                        .id(item.id)
                    }
                }
                .padding(PopupRow.listPadding)
            }
            .onChange(of: popup.highlighted) { _, index in
                if popup.items.indices.contains(index) { reader.scrollTo(popup.items[index].id) }
            }
        }
        .floatingSurface()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(popup.kind == .slash ? L("Inserir", "Insert") : L("Notas", "Notes"))
    }
}

private struct EditorPopupRow: View {
    let item: EditorPopup.Item
    let isHighlighted: Bool
    let height: CGFloat
    let action: @MainActor () -> Void
    let onHover: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: PopupRow.spacing) {
                Image(systemName: item.symbol)
                    .font(NTheme.Fonts.symbol(13))
                    .foregroundStyle(isHighlighted ? NTheme.textPrimary : NTheme.textSecondary)
                    .frame(width: PopupRow.symbol)
                Text(item.title).nText(.body, NTheme.textPrimary).lineLimit(1)
                Spacer(minLength: PopupRow.gap)
                if let hint = item.hint {
                    Text(hint).nText(isSlash ? .code : .caption, NTheme.textTertiary).fixedSize()
                }
            }
            .padding(.horizontal, PopupRow.padding)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .background(
                isHighlighted ? NTheme.surfaceActive : .clear,
                in: RoundedRectangle(cornerRadius: NTheme.Radius.control - 2, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(EditorRowStyle())
        .onContinuousHover { phase in
            if case .active = phase { onHover() }
        }
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }

    private var isSlash: Bool { if case .slash = item { true } else { false } }
}

/// No look of its own: the highlight already follows the pointer.
private struct EditorRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}
