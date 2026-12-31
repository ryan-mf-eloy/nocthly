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
    @State private var hasArrived = false

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            HStack(alignment: .top, spacing: NTheme.Space.m) {
                mark.frame(width: 20, height: 28)
                texts.frame(minHeight: 28)
                Spacer(minLength: 0)
                NIconButton("xmark", label: L("Dispensar", "Dismiss"), action: onDismiss)
            }
            .contentShape(Rectangle())
            .onTapGesture { if peek.route != nil { onOpen() } }
            if !peek.actions.isEmpty {
                HStack(spacing: NTheme.Space.s) {
                    ForEach(peek.actions.filter { $0.symbol == nil }) { action in
                        NButton(action.title, kind: action.isPrimary ? .primary : .secondary, size: .small) { onAction(action) }
                    }
                    // Out of the way of the answers to the question.
                    Spacer(minLength: 0)
                    ForEach(peek.actions.filter { $0.symbol != nil }) { action in
                        NIconButton(action.symbol ?? "", label: action.title) { onAction(action) }
                    }
                }
                .padding(.leading, 20 + NTheme.Space.m)
            }
        }
        .padding(.leading, NTheme.Space.xxl)
        .padding(.trailing, NTheme.Space.m)
        .padding(.top, NTheme.Space.s)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(peek.title)
        .onAppear {
            hasArrived = true
            AccessibilityNotification.Announcement("\(peek.title). \(peek.message)").post()
        }
    }

    @ViewBuilder private var mark: some View {
        if let service = peek.service {
            ServiceIcon(id: service, name: service, size: 20).accessibilityHidden(true)
        } else if let app = peek.app {
            NAppIcon(app, name: peek.title, size: 22).accessibilityHidden(true)
        } else {
            Image(systemName: peek.symbol)
                .font(NTheme.Fonts.symbol(16))
                .foregroundStyle(peek.leadsWithMessage ? NTheme.accentText : NTheme.textPrimary)
                .symbolEffect(.bounce, value: hasArrived)
                .accessibilityHidden(true)
        }
    }

    private var texts: some View {
        let lines = NotchLayout.lines(of: peek)
        return VStack(alignment: .leading, spacing: 3) {
            Text(peek.title)
                .nText(peek.leadsWithMessage ? .caption : .title, peek.leadsWithMessage ? NTheme.textSecondary : NTheme.textPrimary)
                .lineLimit(lines.title)
            if !peek.message.isEmpty {
                Text(peek.message)
                    .nText(peek.leadsWithMessage ? .reading : .caption, peek.leadsWithMessage ? NTheme.textPrimary : NTheme.textSecondary)
                    .lineSpacing(peek.leadsWithMessage ? 2 : 1)
                    .lineLimit(max(lines.message, 1))
            }
        }
    }
}
