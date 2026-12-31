import Accessibility
import NocthlyCore
import SwiftUI

/// A question that must be answered before going on. Return takes the highlighted button, Tab and the arrows switch,
/// Esc cancels.
public struct NConfirm: View {
    enum Choice: Hashable { case cancel, confirm }

    private let title: String
    private let message: String?
    private let confirmTitle: String
    private let cancelTitle: String?
    private let isDestructive: Bool
    private let onConfirm: @MainActor () -> Void
    private let onCancel: @MainActor () -> Void
    @State private var choice: Choice
    @FocusState private var isFocused: Bool

    /// - Parameters:
    ///   - isDestructive: red button, and Return cancels until the person picks the other one.
    public init(
        _ title: String, message: String? = nil, confirmTitle: String, cancelTitle: String? = nil,
        isDestructive: Bool = false, onConfirm: @escaping @MainActor () -> Void, onCancel: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.message = message
        self.confirmTitle = confirmTitle
        self.cancelTitle = cancelTitle
        self.isDestructive = isDestructive
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        _choice = State(initialValue: isDestructive ? .cancel : .confirm)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.l) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).nText(.title, NTheme.textPrimary).accessibilityAddTraits(.isHeader)
                if let message {
                    Text(message).nText(.body, NTheme.textSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: NTheme.Space.s) {
                Spacer(minLength: 0)
                NButton(cancelName, action: onCancel)
                    .focusRing(isFocused && choice == .cancel, in: Capsule())
                NButton(confirmTitle, kind: isDestructive ? .danger : .primary, action: onConfirm)
                    .focusRing(isFocused && choice == .confirm, in: Capsule())
            }
        }
        .padding(NTheme.Space.xl)
        .frame(maxWidth: 340)
        .floatingSurface()
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .tab, .return, .escape], phases: .down) { press in
            switch press.key {
            case .return: choice == .confirm ? onConfirm() : onCancel()
            case .escape: onCancel()
            default: choice = choice == .confirm ? .cancel : .confirm
            }
            return .handled
        }
        .onExitCommand { onCancel() }
        .task { isFocused = true }
        // The focus stays on the whole question, so VoiceOver has to be told what is asked and what Return would do.
        .onAppear { announce([title, message].compactMap(\.self).joined(separator: ". ")) }
        .onChange(of: choice) { _, choice in announce(choice == .confirm ? confirmTitle : cancelName) }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { onCancel() }
    }

    private var cancelName: String { cancelTitle ?? L("Cancelar", "Cancel") }

    private func announce(_ text: String) { AccessibilityNotification.Announcement(text).post() }
}

extension View {
    /// Asks for confirmation over the whole panel. Use it instead of `.alert` and `.confirmationDialog`.
    public func nConfirm(
        isPresented: Binding<Bool>, title: String, message: String? = nil, confirmTitle: String,
        cancelTitle: String? = nil, isDestructive: Bool = false, onConfirm: @escaping @MainActor () -> Void
    ) -> some View {
        panelOverlay(isPresented: isPresented.wrappedValue, placement: .modal, onOutsideClick: { isPresented.wrappedValue = false }) {
            NConfirm(
                title, message: message, confirmTitle: confirmTitle, cancelTitle: cancelTitle, isDestructive: isDestructive,
                onConfirm: {
                    isPresented.wrappedValue = false
                    onConfirm()
                },
                onCancel: { isPresented.wrappedValue = false }
            )
        }
    }
}
