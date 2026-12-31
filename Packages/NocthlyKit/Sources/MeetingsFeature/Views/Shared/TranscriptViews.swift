import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The names the transcript needs: how the person is called, to light it up, and whose avatar is whose.
nonisolated struct TranscriptPeople: Hashable, Sendable {
    var me: String
    var names: [String]
    var colors: PeopleColors

    /// - Parameter voices: who spoke, in the order they first did.
    init(_ settings: AppSettings, voices: [String]) {
        colors = PeopleColors(voices)
        let name = settings.general.userName.trimmingCharacters(in: .whitespacesAndNewlines)
        me = name.isEmpty ? TranscriptSpeaker.me.title : name
        names = CalledName.names(in: settings)
    }
}

/// One line of the transcript.
private struct TranscriptRowView: View, nonisolated Equatable {
    let row: TranscriptRow
    let query: String
    let people: TranscriptPeople
    let shots: ShotsModel
    /// Just arrived at from a citation, or the current search match.
    let isMarked: Bool
    /// What is being said right after it, and may still change.
    var ending: String?

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.row == rhs.row && lhs.ending == rhs.ending && lhs.query == rhs.query && lhs.people == rhs.people && lhs.isMarked == rhs.isMarked
    }

    var body: some View {
        switch row.content {
        case .speech(let segment):
            let speaker = TranscriptSpeaker(segment)
            SpeechLine(speaker: row.startsTurn ? speaker : nil, time: row.time, people: people, isMarked: isMarked) { words(of: segment, by: speaker) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(speaker.title), \(MeetingText.stamp(segment.start)). \(segment.text) \(ending ?? "")")
        case .shot(let shot):
            ShotThumbnail(shot: shot, shots: shots)
                .padding(.leading, SpeechGrid.text)
                .padding(.vertical, NTheme.Space.s)
        }
    }

    @ViewBuilder
    private func words(of segment: TranscriptSegment, by speaker: TranscriptSpeaker) -> some View {
        if query.isEmpty {
            // Whoever says their own name is not calling anybody.
            CalledText(
                text: segment.text, ranges: speaker == .me ? [] : CalledName.ranges(of: people.names, in: segment.text), ending: ending
            )
        } else {
            Text(HighlightedText.make(segment.text, query: query))
        }
    }
}

private nonisolated enum SpeechGrid {
    static let avatar: CGFloat = 22
    static let gap: CGFloat = 10
    static let text = avatar + gap
    static let draft = CalledText.draft
}

/// What somebody said. The one who starts to talk has a face, a name and the minute.
private struct SpeechLine<Words: View>: View {
    let speaker: TranscriptSpeaker?
    let time: TimeInterval?
    let people: TranscriptPeople
    var isMarked = false
    var isDraft = false
    @ViewBuilder let words: () -> Words

    var body: some View {
        HStack(alignment: .top, spacing: SpeechGrid.gap) {
            ZStack {
                if let speaker {
                    NAvatar(name: speaker == .me ? people.me : speaker.title, side: SpeechGrid.avatar, isMe: speaker == .me, colors: people.colors)
                }
            }
            .frame(width: SpeechGrid.avatar)
            VStack(alignment: .leading, spacing: 2) {
                if let speaker {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(speaker.title).nText(.label, NTheme.textPrimary).lineLimit(1)
                        if let time { Text(MeetingText.stamp(time)).font(NTheme.Fonts.number(11, weight: .regular)).foregroundStyle(NTheme.textTertiary) }
                    }
                }
                words()
                    .nText(.body, NTheme.textPrimary.opacity(isDraft ? SpeechGrid.draft : 0.85))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 2)
        .background {
            RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous)
                .fill(NTheme.textPrimary.opacity(isMarked ? 0.1 : 0))
                .padding(.horizontal, -NTheme.Space.s).padding(.vertical, -2)
        }
        .padding(.top, speaker == nil ? 0 : NTheme.Space.m)
        .animation(.easeOut(duration: 0.35), value: isMarked)
    }
}

/// The transcript, scrolling. While a meeting runs it follows what is said, until the person scrolls up.
struct TranscriptList: View {
    let rows: [TranscriptRow]
    var drafts: [LiveMeetingModel.Draft] = []
    var endings: [UUID: String] = [:]
    /// Changes when something is added at the end. `nil` for a finished transcript, which starts at the top.
    var tail: Int?
    var query = ""
    var destination: TranscriptDestination?
    let people: TranscriptPeople
    let shots: ShotsModel

    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var tracker = FollowTracker()
    @State private var isAnimating = false
    @State private var marked: UUID?
    @State private var hasAppeared = false

    private static let end = "end"

    var body: some View {
        ScrollViewReader { proxy in
            NScroll {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { row in
                        TranscriptRowView(
                            row: row, query: query, people: people, shots: shots, isMarked: row.id == marked, ending: endings[row.id]
                        )
                            .equatable()
                            .id(row.id)
                    }
                    ForEach(drafts) { DraftLine(draft: $0, people: people) }
                    Color.clear.frame(height: NTheme.Space.m).id(Self.end)
                }
                .padding(.leading, NTheme.Space.inset)
                // Clear of the scroll bar.
                .padding(.trailing, NTheme.Space.m)
            }
            .defaultScrollAnchor(tail == nil ? .top : .bottom, for: .initialOffset)
            .onScrollGeometryChange(for: FollowTracker.Extent.self) { geometry in
                FollowTracker.Extent(
                    offset: geometry.contentOffset.y, content: geometry.contentSize.height, container: geometry.containerSize.height
                )
            } action: { old, new in
                var next = tracker
                next.moved(from: old, to: new, isAnimating: isAnimating)
                if next != tracker { tracker = next }
            }
            .onScrollPhaseChange { _, phase in isAnimating = phase == .animating }
            .onChange(of: tail) { if tracker.isFollowing { scrollToEnd(proxy) } }
            .task(id: destination) { await go(to: destination, proxy) }
            .overlay(alignment: .bottom) {
                if tail != nil, !tracker.isFollowing {
                    BackToNow {
                        tracker.follow()
                        scrollToEnd(proxy)
                    }
                    .transition(.opacity.combined(with: .offset(y: 8)))
                }
            }
            .nAnimation(.control, value: tracker.isFollowing)
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { proxy.scrollTo(Self.end, anchor: .bottom) }
    }

    private func go(to destination: TranscriptDestination?, _ proxy: ScrollViewProxy) async {
        let isFirst = !hasAppeared
        hasAppeared = true
        // The rows have to exist before they can be scrolled to.
        if isFirst { try? await Task.sleep(for: .milliseconds(50)) }
        guard !Task.isCancelled else { return }
        guard let destination else {
            if tail != nil, tracker.isFollowing { proxy.scrollTo(Self.end, anchor: .bottom) }
            return
        }
        tracker.stop()
        withAnimation(isFirst ? nil : NMotion.route.animation(reduced: reduceMotion)) {
            proxy.scrollTo(destination.rowID, anchor: UnitPoint(x: 0.5, y: 0.35))
        }
        marked = destination.rowID
        // A search keeps its match marked; a citation only points at it.
        guard query.isEmpty else { return }
        try? await Task.sleep(for: .seconds(1.8))
        if !Task.isCancelled { marked = nil }
    }
}

/// Text that may still change.
private struct DraftLine: View {
    let draft: LiveMeetingModel.Draft
    let people: TranscriptPeople

    var body: some View {
        SpeechLine(speaker: draft.startsTurn ? TranscriptSpeaker(source: draft.source, name: nil) : nil, time: nil, people: people, isDraft: true) {
            Text(draft.text).contentTransition(.opacity)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Floats over the words, so it is opaque.
private struct BackToNow: View {
    let action: @MainActor () -> Void

    var body: some View {
        QuietButton(cornerRadius: NTheme.minimumTarget / 2, action: action) { isHovered in
            HStack(spacing: 6) {
                Image(systemName: "arrow.down").font(NTheme.Fonts.symbol(11, weight: .medium))
                Text(L("Voltar ao agora", "Back to now")).nText(.label)
            }
            .foregroundStyle(isHovered ? NTheme.textPrimary : NTheme.textSecondary)
            .padding(.horizontal, NTheme.Space.m)
            .frame(height: NTheme.minimumTarget)
            .floatingSurface(cornerRadius: NTheme.minimumTarget / 2)
        }
        .padding(.bottom, NTheme.Space.s)
    }
}
