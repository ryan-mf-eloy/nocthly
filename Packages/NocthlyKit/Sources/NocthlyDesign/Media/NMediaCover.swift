import NocthlyCore
import SwiftUI

/// What is playing, once its cover is ready.
public nonisolated struct PlayingTrack: Sendable {
    public var playing: NowPlaying
    public var art: CoverArt

    public init(playing: NowPlaying, art: CoverArt) {
        self.playing = playing
        self.art = art
    }
}

/// Follows what is playing for a line, a notice or the closed notch. Draws nothing while nothing plays, and never a
/// title that is ahead of its cover.
public struct NPlayingReader<Content: View>: View {
    @State private var track: PlayingTrack?
    private let media: any MediaService
    private let covers: CoverStore
    private let content: (PlayingTrack) -> Content

    public init(_ media: any MediaService, covers: CoverStore = .shared, @ViewBuilder content: @escaping (PlayingTrack) -> Content) {
        self.media = media
        self.covers = covers
        self.content = content
    }

    public var body: some View {
        ZStack {
            // Something has to be there for the task to run.
            Color.clear.frame(width: 0, height: 0)
            if let track { content(track).transition(.opacity) }
        }
        .nAnimation(.control, value: track == nil)
        .task {
            for await playing in media.steadyNowPlaying() {
                guard let playing else {
                    track = nil
                    continue
                }
                track = PlayingTrack(playing: playing, art: await covers.art(for: playing))
            }
        }
    }
}

/// The small cover of what is playing. It fills the square it is given, and one gives way to the next.
public struct NMediaCover: View {
    private let track: PlayingTrack
    private let radius: CGFloat

    /// - Parameter radius: smaller than the corner it sits in, by the distance between them.
    public init(_ track: PlayingTrack, radius: CGFloat) {
        self.track = track
        self.radius = radius
    }

    public var body: some View {
        ZStack {
            CoverPicture(track.art, kind: track.playing.kind, isSmall: true)
                .id(Picture(id: track.playing.id, hasImage: track.art.small != nil))
                .transition(.opacity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .animation(.easeInOut(duration: 0.3), value: Picture(id: track.playing.id, hasImage: track.art.small != nil))
        .accessibilityHidden(true)
    }

    private struct Picture: Hashable {
        var id: String
        var hasImage: Bool
    }
}

/// A cover filled into its frame, or the sleeve when there is none.
public struct CoverPicture: View {
    private let art: CoverArt
    private let kind: NowPlaying.Kind
    private let isSmall: Bool

    /// - Parameter isSmall: for a few points of screen.
    public init(_ art: CoverArt, kind: NowPlaying.Kind, isSmall: Bool = false) {
        self.art = art
        self.kind = kind
        self.isSmall = isSmall
    }

    public var body: some View {
        if let image = isSmall ? art.small : art.image {
            Color.clear
                .overlay { Image(decorative: image, scale: 2).resizable().interpolation(.high).aspectRatio(contentMode: .fill) }
                .clipped()
        } else {
            CoverSleeve(kind: kind, colors: art.colors)
        }
    }
}

/// Stands for a cover that does not exist: circles of light in the colours of the app, around the sign of what it is.
struct CoverSleeve: View {
    let kind: NowPlaying.Kind
    let colors: CoverColors

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                LinearGradient(
                    colors: [colors.first.mixed(with: colors.mark, by: 0.28).color, colors.second.color, colors.third.color],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                // On a few points they would only be noise.
                if side > 40 {
                    ForEach(0..<Self.circles, id: \.self) { index in
                        let step = Double(index) / Double(Self.circles)
                        Circle()
                            .fill(NTheme.textPrimary.opacity(0.055))
                            .frame(width: side * (0.46 + step * 1.5), height: side * (0.46 + step * 1.5))
                    }
                }
                Image(systemName: symbol)
                    .font(NTheme.Fonts.symbol(side * (side > 40 ? 0.2 : 0.46), weight: .medium))
                    .foregroundStyle(NTheme.textPrimary)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
    }

    private static let circles = 5

    private var symbol: String {
        switch kind {
        case .music: "music.note"
        case .video: "play.fill"
        case .podcast: "mic.fill"
        }
    }
}
