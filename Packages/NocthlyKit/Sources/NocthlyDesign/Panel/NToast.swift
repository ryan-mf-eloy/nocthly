import Accessibility
import NocthlyCore
import SwiftUI

/// A short message that leaves by itself, usually with a way to undo.
public struct NToastItem: Identifiable {
    public let id: UUID
    let message: String
    let symbol: String?
    let actionTitle: String?
    let duration: TimeInterval
    let action: (@MainActor () -> Void)?

    /// - Parameters:
    ///   - actionTitle: the button's text; "Undo" when there is an action and no title.
    ///   - duration: seconds on screen. It waits while the pointer is over it.
    public init(
        _ message: String, symbol: String? = nil, actionTitle: String? = nil, duration: TimeInterval = 4,
        action: (@MainActor () -> Void)? = nil
    ) {
        id = UUID()
        self.message = message
        self.symbol = symbol
        self.actionTitle = actionTitle
        self.duration = duration
        self.action = action
    }

    /// Four seconds are not enough to hear the message, find its button and press it.
    func time(withVoiceOver isVoiceOverOn: Bool) -> TimeInterval { isVoiceOverOn && action != nil ? max(duration, 30) : duration }
}

/// The toast itself. Usually shown with `nToast(_:)`.
public struct NToast: View {
    private struct Countdown: Equatable {
        var id: UUID
        var isHovered: Bool
    }

    private let item: NToastItem
    private let onDismiss: @MainActor () -> Void
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @State private var isHovered = false
    @State private var isLeaving = false

    public init(_ item: NToastItem, onDismiss: @escaping @MainActor () -> Void) {
        self.item = item
        self.onDismiss = onDismiss
    }

    public var body: some View {
        HStack(spacing: NTheme.Space.s) {
            if let symbol = item.symbol {
                Image(systemName: symbol).font(NTheme.Fonts.symbol(12)).foregroundStyle(NTheme.textSecondary)
                    .accessibilityHidden(true)
            }
            Text(item.message).nText(.body, NTheme.textPrimary).lineLimit(2)
            if let action = item.action {
                NButton(item.actionTitle ?? L("Desfazer", "Undo"), size: .small) {
                    action()
                    onDismiss()
                }
                // A short message beside it would get half of the room, and the button would be cut.
                .fixedSize()
            }
        }
        .padding(.leading, NTheme.Space.l)
        .padding(.trailing, item.action == nil ? NTheme.Space.l : 5)
        .frame(minHeight: 38)
        .floatingSurface(cornerRadius: 19)
        .opacity(isLeaving ? 0 : 1)
        .onHover { isHovered = $0 }
        .onAppear { AccessibilityNotification.Announcement(item.message).post() }
        .task(id: Countdown(id: item.id, isHovered: isHovered)) {
            guard !isHovered else { return }
            do {
                try await Task.sleep(for: .seconds(item.time(withVoiceOver: isVoiceOverOn)))
                withAnimation(NMotion.fade) { isLeaving = true }
                try await Task.sleep(for: .seconds(NMotion.reducedDuration))
                onDismiss()
            } catch {
                isLeaving = false
            }
        }
        .accessibilityElement(children: .contain)
    }
}

extension View {
    /// Shows a toast at the bottom of the panel while the item is not `nil`, and sets it back to `nil` when it leaves.
    public func nToast(_ item: Binding<NToastItem?>) -> some View {
        panelOverlay(isPresented: item.wrappedValue != nil, placement: .bottom) {
            if let current = item.wrappedValue {
                NToast(current) {
                    if item.wrappedValue?.id == current.id { item.wrappedValue = nil }
                }
                .id(current.id)
            }
        }
    }
}
