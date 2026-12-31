import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The last things the person touched, side by side.
struct RecentRow: View {
    let model: HomeModel

    private static let height: CGFloat = 46

    var body: some View {
        HStack(spacing: NTheme.Space.s) {
            switch model.recents {
            case .loading:
                Color.clear
            case .failed:
                note(L("Não foi possível abrir seus itens recentes.", "Your recent items could not be opened.")) {
                    NButton(L("Tentar de novo", "Try again"), kind: .ghost, size: .small) { Task { await model.loadRecents() } }
                }
            case .items(let items) where items.isEmpty:
                note(L("Suas notas, conversas, reuniões e capturas recentes ficam aqui.",
                       "Your recent notes, conversations, meetings and captures stay here.")) { EmptyView() }
            case .items(let items):
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    RecentCard(item: item, model: model).staggeredAppear(index: index)
                }
                // Keeps the cards the same size when there are few.
                ForEach(items.count..<max(HomeRecents.limit, items.count), id: \.self) { _ in Color.clear.accessibilityHidden(true) }
            }
        }
        .frame(height: Self.height)
    }

    private func note(_ text: String, @ViewBuilder action: () -> some View) -> some View {
        HStack(spacing: NTheme.Space.s) {
            Text(text).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(2)
            action()
        }
        .frame(maxWidth: .infinity)
    }
}

private struct RecentCard: View {
    let item: RecentItem
    let model: HomeModel

    var body: some View {
        // Read once: a list of recent things does not need to age while it is looked at.
        let age = HomeTime(now: model.now()).age(of: item.date)
        NRow(item.title, subtitle: age) {
            model.open(item.route)
        } leading: {
            RecentMark(kind: item.kind)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(NTheme.surface, in: RoundedRectangle(cornerRadius: NTheme.Radius.control + 2, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.kindName): \(item.title), \(age)")
    }
}

private struct RecentMark: View {
    let kind: RecentItem.Kind

    var body: some View {
        Group {
            switch kind {
            case .screenshot(let image):
                AsyncRemoteImage(url: image, maximumSide: 26) { _ in icon("captures") }
            case .recording: icon("captures")
            case .note: icon("notes")
            case .meeting: icon("meetings")
            case .conversation:
                Image(systemName: "bubble.left.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(NTheme.surfaceActive)
            }
        }
        .frame(width: 26, height: 26)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .accessibilityHidden(true)
    }

    private func icon(_ id: String) -> some View { ServiceIcon(id: id, name: "", size: 26) }
}
