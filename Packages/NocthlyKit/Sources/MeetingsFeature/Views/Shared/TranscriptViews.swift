import NocthlyCore
import NocthlyDesign
import SwiftUI

/// One line of the transcript.
struct TranscriptRowView: View, nonisolated Equatable {
    let row: TranscriptRow
    let query: String
    let folder: URL?
    /// Just arrived at from a citation, or the current search match.
    let isMarked: Bool
    let onOpenShot: @MainActor (MeetingShot) -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.row == rhs.row && lhs.query == rhs.query && lhs.folder == rhs.folder && lhs.isMarked == rhs.isMarked
    }

    var body: some View {
        switch row.content {
        case .speech(let segment):
            SpeechLine(
                time: row.showsTime ? row.time : nil, speaker: row.startsTurn ? row.speaker : nil,
                text: HighlightedText.make(segment.text, query: query), color: NTheme.textPrimary, isMarked: isMarked
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(TranscriptSpeaker(segment).title), \(MeetingText.stamp(segment.start)). \(segment.text)")
        case .shot(let shot):
            HStack(alignment: .top, spacing: NTheme.Space.m) {
                TimeMark(time: row.showsTime ? row.time : nil)
                ShotThumbnail(shot: shot, folder: folder) { onOpenShot(shot) }
                Spacer(minLength: 0)
            }
            .padding(.vertical, NTheme.Space.s)
        }
    }
}

struct SpeechLine: View {
    let time: TimeInterval?
    let speaker: TranscriptSpeaker?
    let text: AttributedString
    let color: Color
    var isMarked = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.m) {
            TimeMark(time: time)
            VStack(alignment: .leading, spacing: 3) {
                if let speaker {
                    Text(speaker.title).font(NTheme.Fonts.captionStrong).foregroundStyle(speaker.color).lineLimit(1)
                }
                Text(text).font(NTheme.Fonts.body).foregroundStyle(color).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 3)
        // Clear of the scroll bar.
        .padding(.trailing, NTheme.Space.m)
        .background(NTheme.textPrimary.opacity(isMarked ? 0.13 : 0), in: RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous))
        .padding(.top, speaker == nil ? 0 : NTheme.Space.s)
        .animation(.easeOut(duration: 0.35), value: isMarked)
    }
}

/// The minute, in a column of its own.
private struct TimeMark: View {
    let time: TimeInterval?

    var body: some View {
        Text(time.map(MeetingText.stamp) ?? "")
            .font(NTheme.Fonts.number(10.5, weight: .regular))
            .foregroundStyle(NTheme.textPrimary.opacity(0.46))
            .frame(width: 44, alignment: .trailing)
            .accessibilityHidden(true)
    }
}

/// The transcript, scrolling. While a meeting runs it follows what is said, until the person scrolls up.
struct TranscriptList: View {
    let rows: [TranscriptRow]
    var drafts: [LiveMeetingModel.Draft] = []
    /// Changes when something is added at the end. `nil` for a finished transcript, which starts at the top.
    var tail: Int?
    var query = ""
    var destination: TranscriptDestination?
    let folder: URL?
    let onOpenShot: @MainActor (MeetingShot) -> Void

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
                        TranscriptRowView(row: row, query: query, folder: folder, isMarked: row.id == marked, onOpenShot: onOpenShot)
                            .equatable()
                            .id(row.id)
                    }
                    ForEach(drafts) { DraftLine(draft: $0) }
                    Color.clear.frame(height: NTheme.Space.m).id(Self.end)
                }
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

    var body: some View {
        SpeechLine(
            time: nil, speaker: draft.startsTurn ? TranscriptSpeaker(source: draft.source, name: nil) : nil,
            text: AttributedString(draft.text), color: NTheme.textPrimary.opacity(0.52)
        )
        .contentTransition(.opacity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

private struct BackToNow: View {
    let action: @MainActor () -> Void

    var body: some View {
        NButton(L("Voltar ao agora", "Back to now"), symbol: "arrow.down", kind: .primary, size: .small, action: action)
            .padding(.bottom, NTheme.Space.s)
    }
}
