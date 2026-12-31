import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The last three things the person touched.
struct RecentList: View {
    let model: HomeModel

    var body: some View {
        // The rows overlap by the room their highlight keeps around the text.
        VStack(alignment: .leading, spacing: -6) {
            switch model.recents {
            case .loading:
                Color.clear
            case .failed:
                NRow(L("Recentes indisponíveis", "Recent items unavailable"), action: nil) {
                    EmptyView()
                } trailing: {
                    NButton(L("Tentar de novo", "Try again"), kind: .ghost, size: .small) { Task { await model.loadRecents() } }
                }
            case .items(let items):
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    RecentRow(item: item, model: model).staggeredAppear(index: index)
                }
            }
        }
    }
}

private struct RecentRow: View {
    let item: RecentItem
    let model: HomeModel

    var body: some View {
        // Read once: a list of recent things does not need to age while it is looked at.
        let age = HomeTime(now: model.now()).age(of: item.date)
        NRow(item.title) {
            model.open(item.route)
        } leading: {
            RecentMark(kind: item.kind, answerer: model.answerer).frame(width: 16)
        } trailing: {
            Text(age)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.kindName): \(item.title), \(age)")
    }
}

/// What kind of thing it is: a small picture of itself, the mark of who answers, or a symbol.
struct RecentMark: View {
    let kind: RecentItem.Kind
    /// Who answers in conversations that do not say.
    let answerer: BackendID?

    var body: some View {
        Group {
            switch kind {
            case .screenshot(let image):
                AsyncRemoteImage(url: image, maximumSide: 20) { _ in symbol("photo") }
                    .frame(width: 18, height: 14)
                    .clipShape(RoundedRectangle(cornerRadius: NTheme.Radius.small / 2, style: .continuous))
            case .recording: symbol("video")
            case .note: symbol("note.text")
            case .meeting: symbol("waveform")
            case .conversation(let backend):
                if let backend = backend ?? answerer {
                    ServiceIcon(id: backend.makerMark, name: backend.makerName, size: 14)
                } else {
                    symbol("bubble.left")
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(NTheme.Fonts.symbol(12)).foregroundStyle(NTheme.textSecondary)
    }
}
