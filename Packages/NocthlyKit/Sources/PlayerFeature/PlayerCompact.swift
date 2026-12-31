import NocthlyCore
import NocthlyDesign
import SwiftUI

/// At the left of the closed notch: the cover, as far from the corner of the notch as from its edges.
public struct PlayerCompactLeading: View {
    private let services: AppServices
    private let onOpen: (@MainActor () -> Void)?

    /// - Parameter onOpen: a click opens the player. Without it, this only shows.
    public init(services: AppServices, onOpen: (@MainActor () -> Void)? = nil) {
        self.services = services
        self.onOpen = onOpen
    }

    public var body: some View {
        NPlayingReader(services.media) { track in
            NMediaCover(track, radius: Self.radii.bottom - Self.inset)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxHeight: 26)
                .padding(.vertical, Self.inset)
                .padding(.leading, Self.radii.top + Self.inset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .accessibilityElement()
                .accessibilityLabel(track.playing.spoken)
                .modifier(OpensPlayer(action: onOpen))
        }
    }

    private static let inset: CGFloat = 5
    private static let radii = NotchLayout.radii(for: .disguised)
}

/// At the right of the closed notch: that it plays, in the colour of the cover.
public struct PlayerCompactTrailing: View {
    private let services: AppServices
    private let onOpen: (@MainActor () -> Void)?

    /// - Parameter onOpen: a click opens the player. Without it, this only shows.
    public init(services: AppServices, onOpen: (@MainActor () -> Void)? = nil) {
        self.services = services
        self.onOpen = onOpen
    }

    public var body: some View {
        NPlayingReader(services.media) { track in
            NPlayingBars(isPlaying: track.playing.isPlaying, color: track.art.colors.mark)
                .padding(.trailing, NTheme.Space.l)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .modifier(OpensPlayer(action: onOpen))
        }
    }
}

/// All of the ear, not only what is drawn in it.
private struct OpensPlayer: ViewModifier {
    let action: (@MainActor () -> Void)?

    func body(content: Content) -> some View {
        if let action {
            Button(action: action) { content.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityHint(L("Abre o player", "Opens the player"))
        } else {
            content
        }
    }
}

/// A new track, for the moment that the notch widens: the cover, what it is and who it is from.
public struct TrackNotice: View {
    private let services: AppServices
    private let peek: Peek
    private let onOpen: @MainActor () -> Void

    public init(services: AppServices, peek: Peek, onOpen: @escaping @MainActor () -> Void) {
        self.services = services
        self.peek = peek
        self.onOpen = onOpen
    }

    public var body: some View {
        let inset = NotchLayout.noticeCoverInset, side = NotchLayout.noticeCover
        Button(action: onOpen) {
            HStack(spacing: NTheme.Space.m) {
                NPlayingReader(services.media) { NMediaCover($0, radius: NTheme.Radius.small + 2) }
                    .frame(width: side, height: side)
                VStack(alignment: .leading, spacing: 2) {
                    Text(peek.title).nText(.title, NTheme.textPrimary).lineLimit(1)
                    if !peek.message.isEmpty { Text(peek.message).nText(.caption, NTheme.textSecondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
                NPlayingReader(services.media) { NPlayingBars(isPlaying: $0.playing.isPlaying, color: $0.art.colors.mark) }
                    .padding(.trailing, NTheme.Space.xs)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, inset)
        .padding(.bottom, inset)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .accessibilityLabel(L("Tocando agora: \(peek.title), \(peek.message)", "Now playing: \(peek.title), \(peek.message)"))
        .accessibilityHint(L("Abre o player", "Opens the player"))
    }

    /// What the notice says about a track.
    public static func peek(for playing: NowPlaying, id: UUID) -> Peek {
        Peek(id: id, symbol: "music.note", isTrack: true, title: playing.shownTitle, message: playing.artist, route: .player, duration: 3)
    }
}

nonisolated extension NowPlaying {
    fileprivate var spoken: String {
        let what = [shownTitle, artist].filter { !$0.isEmpty }.joined(separator: ", ")
        return isPlaying ? L("Tocando \(what)", "Playing \(what)") : L("Pausado: \(what)", "Paused: \(what)")
    }
}
