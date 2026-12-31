import NocthlyCore
import NocthlyDesign
import SwiftUI

extension View {
    /// Makes the panel as tall as this content and the header above it.
    func fitsPanel(_ notch: NotchModel) -> some View {
        onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            notch.fitPanel(height: height + PanelFit.header(notch))
        }
    }

    /// Starts with the keyboard, when the panel has it, so the arrows and Return work before anything is clicked.
    ///
    /// - Parameter isWanted: `false` while a field inside has it. It comes back afterwards.
    func takesKeys(_ isWanted: Bool = true) -> some View { modifier(KeyTarget(isWanted: isWanted)) }
}

enum PanelFit {
    /// What `NPanelHeader` takes.
    static func header(_ notch: NotchModel) -> CGFloat { max(notch.notchSize.height, 30) + NTheme.Space.xs }
}

private struct KeyTarget: ViewModifier {
    let isWanted: Bool
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .task(id: isWanted) { if isWanted { isFocused = true } }
    }
}

typealias PlainRow = NPlainRow

/// The logo of a connection. A server that nobody knows has none, and gets the sign of what it is.
struct ConnectionLogo: View {
    let model: ConnectionsModel
    let config: ConnectionConfig
    let size: CGFloat

    var body: some View { ServiceIcon(id: model.service(of: config)?.id, name: config.name, size: size).accessibilityHidden(true) }
}

/// "Paste", for who has the hand on the pointer. It is only there when there is something to paste.
struct PasteChip: View {
    let model: ConnectionsModel

    var body: some View {
        if model.offer != nil {
            NButton(title, symbol: "doc.on.clipboard", kind: .ghost, size: .small) { model.pasteFromClipboard() }
                .transition(.opacity.combined(with: .offset(x: 6)))
        }
    }

    private var title: String { model.offerName.map { L("Colar \($0)", "Paste \($0)") } ?? L("Colar", "Paste") }
}

/// Text that has to be read exactly, such as a command: whole, however many lines it takes.
struct ExactText: View {
    let text: String

    init(_ text: String) { self.text = revealed(text) }

    var body: some View {
        Text(text)
            .nText(.code, NTheme.textPrimary)
            .lineSpacing(3)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One line that asks to be careful.
struct Caution: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle").font(NTheme.Fonts.symbol(11)).accessibilityHidden(true)
            Text(text).nText(.caption).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(NTheme.warning)
        .accessibilityElement(children: .combine)
    }
}
