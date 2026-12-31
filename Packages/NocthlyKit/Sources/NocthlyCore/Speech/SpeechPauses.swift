import Foundation

/// Notices the end of what somebody said, from the loudness alone.
public struct SpeechPauses: Sendable {
    /// Quiet that ends a stretch of speech. Between words it is shorter.
    public static let length: TimeInterval = 0.8
    /// What a room does not reach by itself.
    private static let quietest: Float = -50
    /// How far speech is above the noise around it.
    private static let margin: Float = 9

    /// Follows the noise of the room: down at once, up over half a minute.
    private var noise: Float = -70
    private var speechEnd: TimeInterval?

    public init() {}

    public var isSpeaking: Bool { speechEnd != nil }

    /// - Returns: `true` once per stretch of speech, when the quiet after it lasted.
    public mutating func hear(_ chunk: AudioChunk) -> Bool {
        guard !chunk.samples.isEmpty else { return false }
        let loudness = max(Loudness.decibels(Loudness.rms(chunk.samples)), -90)
        let isSpeech = loudness > max(noise + Self.margin, Self.quietest)
        noise = loudness < noise ? loudness : noise + (loudness - noise) * Float(min(1, (chunk.end - chunk.start) / 15))
        if isSpeech {
            speechEnd = chunk.end
            return false
        }
        guard let end = speechEnd, chunk.end - end >= Self.length else { return false }
        speechEnd = nil
        return true
    }
}
