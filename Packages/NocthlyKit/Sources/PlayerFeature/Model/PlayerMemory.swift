import NocthlyCore

/// The last thing that played since the app started, for "Tocar de novo". Never written anywhere.
public final class PlayerMemory {
    public static let shared = PlayerMemory()

    public private(set) var last: NowPlaying?

    public init() {}

    public func remember(_ playing: NowPlaying) { last = playing }
    public func forget() { last = nil }
}
