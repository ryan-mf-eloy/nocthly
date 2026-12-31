import Accessibility
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The notice that drops from the notch.
struct PeekView: View {
    let peek: Peek
    let onOpen: @MainActor () -> Void
    let onAction: @MainActor (Peek.Action) -> Void
    let onDismiss: @MainActor () -> Void

    var body: some View {
        let lines = NotchLayout.lines(of: peek)
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            HStack(alignment: .top, spacing: NTheme.Space.m) {
                Image(systemName: peek.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(NTheme.textPrimary)
                    .frame(width: 32, height: 32)
                    .background(NTheme.surfaceActive, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(peek.title).font(NTheme.Fonts.label).foregroundStyle(NTheme.textPrimary).lineLimit(lines.title)
                    if !peek.message.isEmpty {
                        Text(peek.message).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
                            .lineLimit(max(lines.message, 2))
                    }
                }
                .frame(minHeight: 32)
                Spacer(minLength: 0)
                NIconButton("xmark", label: L("Dispensar", "Dismiss"), action: onDismiss)
            }
            .contentShape(Rectangle())
            .onTapGesture { if peek.route != nil { onOpen() } }
            if !peek.actions.isEmpty {
                HStack(spacing: NTheme.Space.s) {
                    ForEach(peek.actions) { action in
                        NButton(action.title, kind: action.isPrimary ? .primary : .secondary, size: .small) { onAction(action) }
                    }
                }
                .padding(.leading, 32 + NTheme.Space.m)
            }
        }
        .padding(.horizontal, NTheme.Space.xl)
        .padding(.vertical, NTheme.Space.s)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(peek.title)
        .onAppear { AccessibilityNotification.Announcement("\(peek.title). \(peek.message)").post() }
    }
}
