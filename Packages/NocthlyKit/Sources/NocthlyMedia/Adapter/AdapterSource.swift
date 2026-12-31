import Foundation
import NocthlyCore

/// Where the pieces of the adapter are.
public struct AdapterFiles: Hashable, Sendable {
    public var perl: URL
    public var script: URL
    public var framework: URL

    public init(perl: URL = URL(filePath: "/usr/bin/perl"), script: URL, framework: URL) {
        self.perl = perl
        self.script = script
        self.framework = framework
    }

    /// What the app carries. `nil` in a copy built without it, such as the one of `swift build`.
    public static func inside(_ bundle: Bundle) -> AdapterFiles? {
        guard let script = bundle.url(forResource: "mediaremote-adapter", withExtension: "pl"),
              let framework = bundle.privateFrameworksURL?.appending(path: "MediaRemoteAdapter.framework", directoryHint: .isDirectory),
              FileManager.default.fileExists(atPath: framework.path)
        else { return nil }
        return AdapterFiles(script: script, framework: framework)
    }

    func arguments(_ command: [String]) -> [String] { [script.path, framework.path] + command }
}

/// Every app, through `Vendor/mediaremote-adapter`: a program of Apple may read what macOS closed to others, and it loads
/// the framework of the adapter, which writes a line for each change.
struct AdapterSource: MediaSource {
    struct Limits: Sendable {
        /// Before each new start of a stream that was killed. After the last one, this way does not work.
        var waits: [Duration] = [.milliseconds(500), .seconds(5), .seconds(30)]
        /// After running this long, an end says nothing about the next start.
        var steady: Duration = .seconds(600)
        var command: Duration = .seconds(5)
    }

    private let files: AdapterFiles
    private let limits: Limits
    private let reader: AdapterReader
    /// The app of the last reading, which is the one that gets the commands, and what it takes.
    private let target = MutexBox<(app: String?, accepted: Set<Int>?)>((nil, nil))

    init(_ files: AdapterFiles, reader: AdapterReader, limits: Limits = Limits()) {
        self.files = files
        self.reader = reader
        self.limits = limits
    }

    func follow(_ report: @escaping @Sendable (NowPlaying?) async -> Void) async {
        var waits = limits.waits[...]
        while !Task.isCancelled {
            let start = ContinuousClock.now
            let end = await stream(report)
            guard !Task.isCancelled else { return }
            await report(nil)
            // A code other than 0 is a fatal error, and the authors ask not to start it again after one. Anything else is
            // an accident, such as macOS making room.
            if case .code(let code) = end, code != 0 { return }
            if end == nil { return }
            if ContinuousClock.now - start > limits.steady { waits = limits.waits[...] }
            guard let wait = waits.popFirst() else { return }
            try? await Task.sleep(for: wait)
        }
    }

    /// One run, from start to end. `nil` when it cannot start.
    private func stream(_ report: @Sendable (NowPlaying?) async -> Void) async -> Program.End? {
        let (lines, continuation) = AsyncStream.makeStream(of: Data.self)
        let splitter = MutexBox(LineSplitter())
        let program = try? Program(files.perl, files.arguments(["stream", "--micros"])) { data in
            guard let data else {
                if let rest = splitter.withLock({ $0.finish() }) { continuation.yield(rest) }
                return continuation.finish()
            }
            for line in splitter.withLock({ $0.append(data) }) { continuation.yield(line) }
        }
        guard let program else { return nil }
        return await withTaskCancellationHandler {
            var feed = AdapterFeed(), reader = reader
            for await line in lines where feed.read(line, at: Date()) {
                target.withLock { $0 = (feed.reading?.app, feed.reading?.accepted) }
                await report(reader.playing(feed.reading))
            }
            target.withLock { $0 = (nil, nil) }
            return await program.end()
        } onCancel: {
            program.stop()
        }
    }

    func perform(_ command: MediaCommand, in app: String) async -> MediaOutcome {
        let target = target.withLock { $0 }
        // macOS has one app that gets commands, and it may have changed since the person saw the button.
        guard target.app == nil || target.app == app else { return .refused }
        guard let arguments = AdapterCommand.arguments(for: command, accepted: target.accepted) else { return .refused }
        let answer = await Program.run(files.perl, files.arguments(arguments), within: limits.command)
        return switch answer?.end {
        case .code(0): .done
        case .code, nil: .refused
        // It took too long.
        case .signal: .unsure
        }
    }
}
