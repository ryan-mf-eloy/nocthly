import Foundation

public enum DictationUpdate: Hashable, Sendable {
    /// The language is being downloaded. From 0 to 1, when it is known.
    case preparing(progress: Double?)
    /// The microphone is open. What is said from here on is heard.
    case listening
    /// Everything said so far. `settled` does not change any more and `volatile` still may.
    case text(settled: String, volatile: String)
    /// From 0 to 1, at most 15 per second.
    case level(Float)
}

/// Writes in a field what the person says. The sound is not recorded and does not leave this Mac.
public protocol DictationService: Sendable {
    /// Ends when `finish` is called, after a last `.text` with everything settled, or when whoever reads it goes away.
    /// Throws reasons that can be shown, such as a microphone that was not allowed.
    /// - Parameters:
    ///   - locale: `nil` follows the settings of the meetings, then the language of the app.
    ///   - vocabulary: names and terms to favour.
    func listen(locale: String?, vocabulary: [String]) -> AsyncThrowingStream<DictationUpdate, any Error>
    /// Closes the microphone at once and lets the last words settle.
    func finish() async
}
