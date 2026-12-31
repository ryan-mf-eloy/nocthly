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
                Unavailable(L("Recentes indisponíveis", "Recent items unavailable")) { await model.loadRecents() }
            case .items(let items):
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    RecentRow(item: item, model: model).staggeredAppear(index: index)
                }
                if items.isEmpty, let project = model.desk.current {
                    Text(L("Nada em \(project.name) ainda", "Nothing in \(project.name) yet")).nText(.body, NTheme.textTertiary).lineLimit(1)
                        .frame(minHeight: NTheme.Space.row)
                }
            }
        }
        .nAnimation(.control, value: model.recents)
    }
}

private struct RecentRow: View {
    let item: RecentItem
    let model: HomeModel

    var body: some View {
        // Read once: a list of recent things does not need to age while it is looked at.
        let age = HomeTime(now: model.now()).age(of: item.date), project = model.project(of: item)
        NRow(item.title) {
            model.open(item.route)
        } leading: {
            RecentMark(kind: item.kind).frame(width: 16)
        } trailing: {
            HStack(spacing: NTheme.Space.s) {
                if let project { NProjectDot(project) }
                Text(age)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.kindName): \([item.title, project?.name, age].compactMap(\.self).joined(separator: ", "))")
    }
}

/// What kind of thing it is: a small picture of itself, or a symbol.
struct RecentMark: View {
    let kind: RecentItem.Kind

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
            case .conversation: symbol("bubble.left")
            }
        }
        .accessibilityHidden(true)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(NTheme.Fonts.symbol(12)).foregroundStyle(NTheme.textSecondary)
    }
}

/// Something that could not be read, and the way to read it again.
struct Unavailable: View {
    let title: String
    let retry: @MainActor () async -> Void

    init(_ title: String, retry: @escaping @MainActor () async -> Void) {
        self.title = title
        self.retry = retry
    }

    var body: some View {
        HStack(spacing: NTheme.Space.xs) {
            Text(title).nText(.body, NTheme.textSecondary).lineLimit(1)
            NButton(L("Tentar de novo", "Try again"), kind: .ghost, size: .small) { Task { await retry() } }.fixedSize()
        }
    }
}
