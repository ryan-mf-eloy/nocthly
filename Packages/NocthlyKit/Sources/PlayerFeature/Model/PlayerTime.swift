import Foundation
import NocthlyCore

/// Time in words and in digits.
nonisolated enum PlayerTime {
    /// "3:07" or "1:02:45".
    static func label(_ seconds: TimeInterval) -> String {
        let total = whole(seconds)
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        let end = (rest < 10 ? "0" : "") + "\(rest)"
        return hours > 0 ? "\(hours):" + (minutes < 10 ? "0" : "") + "\(minutes):\(end)" : "\(minutes):\(end)"
    }

    /// What is left, so that it and what has passed change at the same time.
    static func remaining(at position: TimeInterval, of duration: TimeInterval) -> String {
        "\u{2212}" + label(TimeInterval(max(Int(duration.rounded()) - whole(position), 0)))
    }

    /// For VoiceOver.
    static func spoken(_ seconds: TimeInterval) -> String {
        let total = whole(seconds)
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        var parts: [String] = []
        if hours > 0 { parts.append(hours == 1 ? L("1 hora", "1 hour") : L("\(hours) horas", "\(hours) hours")) }
        if minutes > 0 { parts.append(minutes == 1 ? L("1 minuto", "1 minute") : L("\(minutes) minutos", "\(minutes) minutes")) }
        if rest > 0 || parts.isEmpty { parts.append(rest == 1 ? L("1 segundo", "1 second") : L("\(rest) segundos", "\(rest) seconds")) }
        return parts.joined(separator: " ")
    }

    private static func whole(_ seconds: TimeInterval) -> Int {
        seconds.isFinite ? Int(min(max(seconds, 0), 1_000_000)) : 0
    }
}

/// When the timeline has to be drawn again: each time the bar grows by a pixel, always on the turn of a second, and never
/// while nothing moves. A song of four minutes needs four drawings per second, not sixty.
nonisolated struct PlayerBeat: Hashable, Sendable {
    /// The first turn of a second.
    var start: Date
    var interval: TimeInterval
    var end: Date

    /// More often than this nobody sees.
    static let most = 24.0

    /// `nil` while there is nothing to follow.
    /// - Parameter pixels: how many the whole bar has.
    init?(_ playing: NowPlaying, pixels: Double) {
        guard playing.isPlaying, playing.rate > 0, let duration = playing.duration, duration > playing.elapsed else { return nil }
        // Of what plays, which passes faster at a higher speed. A whole number of them, so that none jumps over a second.
        let perSecond = max(min((pixels / duration).rounded(.up), (Self.most / playing.rate).rounded(.down)), 1)
        interval = max(1 / perSecond / playing.rate, 1 / Self.most)
        // A hair after the turn, so that rounding never shows the second before.
        start = playing.measuredAt.addingTimeInterval((playing.elapsed.rounded(.up) - playing.elapsed) / playing.rate + 0.004)
        end = playing.measuredAt.addingTimeInterval((duration - playing.elapsed) / playing.rate)
    }

    /// The beats from a moment on, starting with the last one before it. There is always one, or nothing would be drawn.
    func dates(from now: Date) -> some Sequence<Date> {
        let last = (end.timeIntervalSince(start) / interval).rounded(.up)
        let passed = min((now.timeIntervalSince(start) / interval).rounded(.down), last)
        return sequence(state: passed) { step -> Date? in
            let date = start.addingTimeInterval(step * interval)
            // One more after the end puts the bar in its last place.
            guard date < end.addingTimeInterval(interval) else { return nil }
            step += 1
            return date
        }
    }
}
