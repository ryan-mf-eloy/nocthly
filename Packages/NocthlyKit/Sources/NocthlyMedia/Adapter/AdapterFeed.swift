import Foundation
import NocthlyCore

/// Everything the adapter said about what plays now.
struct AdapterReading: Sendable {
    /// All but the picture, by the adapter's own names. See `src/adapter/keys.m`.
    private(set) var values: [String: JSONValue] = [:]
    private(set) var artwork: Data?
    /// Width by height of the picture.
    private(set) var shape: Double?
    private(set) var timeline: Timeline
    /// Some apps say nothing of a pause but that their speed went down to 0.
    private var isStopped = false

    fileprivate init(_ payload: [String: JSONValue], at now: Date) {
        timeline = Timeline(measuredAt: now)
        merge(payload, at: now)
    }

    /// - Parameter changes: `null` takes a value away.
    fileprivate mutating func merge(_ changes: [String: JSONValue], at now: Date) {
        let speed = values["playbackRate"]?.doubleValue ?? 0
        for (key, value) in changes {
            if key == "artworkData" {
                artwork = value.stringValue.flatMap { Data(base64Encoded: $0) }
                shape = artwork.flatMap(PictureShape.of)
            } else {
                values[key] = value.isNull ? nil : value
            }
        }
        // Playing or paused often comes alone, a moment before the new position. Counting from the old one would show a
        // jump: what paused at 1:20 would go back to where it was last measured.
        if changes.keys.contains("playing") || changes.keys.contains("bundleIdentifier") {
            isStopped = false
        } else if let new = changes["playbackRate"]?.doubleValue {
            isStopped = new == 0 && (speed > 0 || isStopped) && !MediaApps.isBrowser(app ?? "")
        }
        let isPlaying = !isStopped && values["playing"]?.flag ?? false
        timeline.set(isPlaying: isPlaying, rate: rate(isPlaying: isPlaying), at: now)
        if !Self.position.isDisjoint(with: changes.keys) {
            timeline.elapsed = seconds("elapsedTimeMicros", "elapsedTime") ?? timeline.elapsed
            timeline.measuredAt = min(measuredAt ?? now, now)
        }
    }

    private static let position: Set = ["elapsedTimeMicros", "elapsedTime", "timestampEpochMicros", "timestamp"]

    private func rate(isPlaying: Bool) -> Double {
        guard let rate = values["playbackRate"]?.doubleValue, rate >= 0 else { return 1 }
        // A browser says 0 while it waits for the network. Others say 0 for a pause, and some never say anything else.
        return rate == 0 && !(isPlaying && MediaApps.isBrowser(app ?? "")) ? 1 : rate
    }

    private var measuredAt: Date? {
        if let micros = values["timestampEpochMicros"]?.doubleValue { return Date(timeIntervalSince1970: micros / 1_000_000) }
        return text("timestamp").flatMap { try? Date($0, strategy: .iso8601) }
    }

    var app: String? { MediaApps.visible(bundleID: text("bundleIdentifier"), parentID: text("parentApplicationBundleIdentifier")) }

    func text(_ key: String) -> String? {
        guard let text = values[key]?.stringValue.map(Metadata.line), !text.isEmpty else { return nil }
        return text
    }

    /// A time in either unit the adapter writes.
    func seconds(_ micros: String, _ plain: String) -> TimeInterval? {
        values[micros]?.doubleValue.map { $0 / 1_000_000 } ?? values[plain]?.doubleValue
    }

    /// The numbers of the commands the app takes now. `nil` when it does not say.
    var accepted: Set<Int>? {
        guard let all = values["supportedCommands"]?.arrayValue else { return nil }
        return Set(all.compactMap { $0["enabled"]?.flag == false ? nil : $0["id"]?.intValue })
    }
}

private extension JSONValue {
    /// Yes or no. On Intel, a `BOOL` of Objective-C can be written as a number.
    var flag: Bool? { boolValue ?? intValue.map { $0 != 0 } }
}

/// Follows the lines of `stream`: a whole reading first, then only what changes in it.
struct AdapterFeed: Sendable {
    /// `nil` when nothing plays.
    private(set) var reading: AdapterReading?
    /// After a line that could not be read, a change would be put on the wrong thing.
    private var needsWhole = true

    private struct Line: Decodable {
        var type: String
        var diff: JSONValue
        var payload: [String: JSONValue]
    }

    /// Whether there is anything new.
    mutating func read(_ line: Data, at now: Date) -> Bool {
        guard line.first == UInt8(ascii: "{") else { return false }
        guard let line = try? JSONDecoder().decode(Line.self, from: line) else {
            needsWhole = true
            return false
        }
        guard line.type == "data" else { return false }
        if line.diff.flag == true {
            guard !needsWhole, reading != nil else { return false }
            reading?.merge(line.payload, at: now)
        } else {
            needsWhole = false
            reading = line.payload.isEmpty ? nil : AdapterReading(line.payload, at: now)
        }
        return true
    }
}
