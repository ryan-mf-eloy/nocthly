/// A transcriber that can end a meeting without losing its last words.
///
/// Cancelling the consumer of `transcribe(_:)` stops at once, and whatever was still being recognised is gone.
public protocol TranscriptionFinishing: MeetingTranscribing {
    /// Stops capturing, delivers what is still being recognised and ends the running stream without an error.
    /// Keep consuming the stream meanwhile. Returns once it ended, at most a few seconds later.
    func finish() async
}
