import NocthlyCore
import SwiftUI

/// A row whose text is a button, and whose controls stay in reach beside it.
public struct NPlainRow<Label: View, Controls: View>: View {
    private let height: CGFloat
    private let isSelected: Bool
    private let action: @MainActor () -> Void
    private let label: Label
    private let controls: (Bool) -> Controls
    @State private var isHovered = false
    @FocusState private var isFocused: Bool
    @Environment(\.nForcedState) private var forced

    /// - Parameter controls: receives whether the pointer, or the cursor of the arrow keys, is over the row.
    public init(
        height: CGFloat = NTheme.Space.row, isSelected: Bool = false, action: @escaping @MainActor () -> Void,
        @ViewBuilder label: () -> Label, @ViewBuilder controls: @escaping (Bool) -> Controls = { _ in EmptyView() }
    ) {
        self.height = height
        self.isSelected = isSelected
        self.action = action
        self.label = label()
        self.controls = controls
    }

    public var body: some View {
        HStack(spacing: NTheme.Space.s) {
            Button(action: action) {
                label.frame(maxWidth: .infinity, minHeight: height, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focused($isFocused)
            .focusEffectDisabled()
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            controls(hovered || isSelected)
        }
        .background { shape.fill(NTheme.textPrimary.opacity(isSelected ? 0.1 : hovered ? 0.07 : 0)).padding(.horizontal, -NRowMetrics.bleed) }
        .focusRing(isFocused, in: shape)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .nAnimation(.press, value: hovered)
        .nAnimation(.press, value: isSelected)
    }

    private var hovered: Bool { forced?.isHovered ?? isHovered }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }
}

/// When a row that opens shows its arrow. Without one its place stays, so the controls of all the rows line up.
public nonisolated enum NDisclosure: Sendable {
    case always
    /// Under the pointer, and while it is open: for a row that mostly leads somewhere else.
    case whenActive
    /// It does not open, among others that do.
    case never
    /// None of the rows opens, and no place is kept.
    case absent
}

public nonisolated enum NExpandableRowMetrics {
    /// What the arrow takes, for a row without one that stands among them.
    public static let arrow = NTheme.minimumTarget - 6 + NTheme.Space.s
}

/// A row that opens in place: what belongs to it comes out from under it, and pushes the rows below.
///
///     NExpandableRow(contents: L("contas", "accounts"), isOpen: isOpen, onToggle: { … }) {
///         Text("Gmail")
///     } controls: { isActive in
///         NStatusDot(label: …)
///     } content: {
///         ForEach(accounts) { … }
///     }
///
/// Animate the list it is in with `nAnimation(.control, value:)` of what is open, so the rows below move along.
public struct NExpandableRow<Label: View, Controls: View, Content: View>: View {
    private let contents: String
    private let height: CGFloat
    private let isOpen: Bool
    private let isSelected: Bool
    private let arrow: NDisclosure
    private let action: (@MainActor () -> Void)?
    private let onToggle: @MainActor () -> Void
    private let label: Label
    private let controls: (Bool) -> Controls
    private let content: Content

    /// - Parameters:
    ///   - contents: what is inside, for the arrow: "Show tools", "Hide tools".
    ///   - action: what a click on the text does, when it is not to open the row.
    ///   - controls: beside the text and before the arrow. Receives whether the row is pointed at or selected.
    public init(
        contents: String, height: CGFloat = NTheme.Space.row, isOpen: Bool, isSelected: Bool = false, arrow: NDisclosure = .always,
        action: (@MainActor () -> Void)? = nil, onToggle: @escaping @MainActor () -> Void, @ViewBuilder label: () -> Label,
        @ViewBuilder controls: @escaping (Bool) -> Controls = { _ in EmptyView() }, @ViewBuilder content: () -> Content
    ) {
        self.contents = contents
        self.height = height
        self.isOpen = isOpen
        self.isSelected = isSelected
        self.arrow = arrow
        self.action = action
        self.onToggle = onToggle
        self.label = label()
        self.controls = controls
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NPlainRow(height: height, isSelected: isSelected, action: action ?? onToggle) {
                label
            } controls: { isActive in
                controls(isActive)
                if arrow != .absent {
                    NIconButton("chevron.down", label: arrowLabel, action: onToggle)
                        .rotationEffect(.degrees(isOpen ? -180 : 0))
                        .opacity(arrow == .always || arrow == .whenActive && (isActive || isOpen) ? 1 : 0)
                        .disabled(arrow == .never)
                        .accessibilityHidden(arrow == .never)
                        .padding(.trailing, -6)
                }
            }
            if isOpen { content.transition(.opacity.combined(with: .offset(y: -6))) }
        }
        .nAnimation(.control, value: isOpen)
    }

    private var arrowLabel: String {
        isOpen ? L("Esconder \(contents)", "Hide \(contents)") : L("Mostrar \(contents)", "Show \(contents)")
    }
}
