import Foundation

extension NowPlaying {
    /// What pauses it, or plays it on. `nil` when the app accepts neither.
    public var toggling: MediaCommand? {
        if commands.contains(.toggle) { return .toggle }
        let command = isPlaying ? MediaCommand.pause : .play
        return commands.contains(command.kind) ? command : nil
    }
}

extension MediaService {
    /// `nowPlaying()` for something to look at. Between two tracks some apps say for an instant that nothing plays, and
    /// whatever shows it would leave and come back: here the end only comes when it lasts.
    public func steadyNowPlaying(patience: Duration = .milliseconds(400)) -> AsyncStream<NowPlaying?> {
        let source = nowPlaying()
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            // Counts what was said. An end that waited is only passed on while it is still the last word.
            let turn = MutexBox(0)
            let reading = Task {
                var isOn = false
                for await playing in source {
                    let isEnd = playing == nil && isOn
                    isOn = playing != nil
                    let own = turn.withLock { turn in
                        turn += 1
                        if !isEnd { continuation.yield(playing) }
                        return turn
                    }
                    guard isEnd else { continue }
                    Task {
                        try? await Task.sleep(for: patience)
                        turn.withLock { if $0 == own { _ = continuation.yield(nil) } }
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in reading.cancel() }
        }
    }
}
