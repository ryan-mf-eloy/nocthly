import NocthlyDesign
import SwiftUI

/// A small thing that goes away with a click.
struct Chip<Icon: View>: View {
    let title: String
    /// What the click does, for VoiceOver.
    let label: String
    let onRemove: @MainActor () -> Void
    @ViewBuilder let icon: Icon

    init(
        title: String, label: String, onRemove: @escaping @MainActor () -> Void, @ViewBuilder icon: () -> Icon = { EmptyView() }
    ) {
        self.title = title
        self.label = label
        self.onRemove = onRemove
        self.icon = icon()
    }

    var body: some View {
        SurfaceButton(radius: NTheme.minimumTarget / 2, action: onRemove) { isHovered in
            HStack(spacing: 6) {
                icon.accessibilityHidden(true)
                Text(title).nText(.label, NTheme.textPrimary).lineLimit(1).truncationMode(.tail)
                Image(systemName: "xmark")
                    .font(NTheme.Fonts.symbol(8, weight: .semibold))
                    .foregroundStyle(isHovered ? NTheme.textPrimary : NTheme.textTertiary)
            }
            .padding(.horizontal, 11)
            .frame(minHeight: NTheme.minimumTarget)
            .frame(maxWidth: 220)
            .fixedSize(horizontal: true, vertical: false)
            .background(isHovered ? NTheme.surfaceActive : NTheme.surface, in: Capsule())
        }
        .accessibilityLabel(label)
    }
}
