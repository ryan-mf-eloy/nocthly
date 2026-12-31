import Foundation

/// A connection to a service. Whoever opens it gives it back only once it is open.
public protocol SpeechSocket: Sendable {
    func send(_ message: SpeechWireMessage) async throws
    /// `nil` once the other side closed it. Throws when it was lost.
    func receive() async throws -> String?
    /// `answered` runs when the other side replies to it.
    func ping(_ answered: @escaping @Sendable () -> Void)
    /// Ends what waits for it too.
    func close()
}

/// Throws a `CloudSpeechProblem` when the service says why.
public typealias SpeechSocketOpening = @Sendable (_ address: URL, _ header: (name: String, value: String)) async throws -> any SpeechSocket

/// One connection to a service, from the first sound of a source to its last word.
public actor SpeechConversation {
    public struct Patience: Sendable {
        public var toOpen = Duration.seconds(5)
        /// Between two looks at whether the other side is still there.
        public var pulse = Duration.seconds(2)
        /// Looks without any answer before the connection counts as lost.
        public var missedPulses = 3
        /// For the last words, once everything was sent.
        public var toFinish = Duration.seconds(3)
        /// After words that may have been the last, for a service that does not say so.
        public var afterLastWords = Duration.milliseconds(700)

        public init() {}
    }

    /// The services ask for at least a tenth of a second at a time.
    private static let sentAtOnce = Int(AudioChunk.sampleRate / 10)

    private let wire: any SpeechWire
    private let source: AudioSource
    private let patience: Patience
    private let emit: @Sendable (TranscriptEvent) -> Void
    private let heard: @Sendable (TimeInterval) -> Void

    /// When the first sound of this connection was said.
    private var origin: TimeInterval = 0
    private var sent: TimeInterval = 0
    private var settledEnd: TimeInterval = 0
    private var open: SpeechPhrases.Phrase?
    private var isReady = false
    private var waitingForReady: CheckedContinuation<Void, Never>?
    private var isLeaving = false
    /// Waited long enough for the last words.
    private var isOver = false
    private var missed = 0
    private var farewellTimer: Task<Void, Never>?

    /// - Parameter heard: called with the time up to which everything was understood.
    public init(
        with wire: any SpeechWire, about source: AudioSource, patience: Patience = Patience(),
        heard: @escaping @Sendable (TimeInterval) -> Void, emit: @escaping @Sendable (TranscriptEvent) -> Void
    ) {
        self.wire = wire
        self.source = source
        self.patience = patience
        self.heard = heard
        self.emit = emit
    }

    /// Transcribes until the chunks end and the last words came. Connects with the first sound, not before.
    public func run(
        _ chunks: AsyncStream<AudioChunk>, session: SpeechWireSession, key: String, opening: @escaping SpeechSocketOpening
    ) async throws {
        var iterator = chunks.makeAsyncIterator()
        guard let first = await iterator.next() else { return }
        origin = first.start

        let socket = try await connect(session: session, key: key, opening: opening)
        isReady = wire.hearsOnceOpen
        try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Bool.self) { group in
                // Each says whether the conversation is over.
                group.addTask { try await self.speak(first, chunks, to: socket) }
                group.addTask { try await self.listen(to: socket) }
                group.addTask { try await self.watch(socket) }
                defer {
                    farewellTimer?.cancel()
                    letSpeak()
                    group.cancelAll()
                    socket.close()
                }
                while let isOver = try await group.next(), !isOver {}
            }
        } onCancel: {
            socket.close()
        }
        try Task.checkCancellation()
        // Said, and never settled.
        if let open { settle(open.text, from: open.start, to: open.end) }
    }

    private func connect(
        session: SpeechWireSession, key: String, opening: @escaping SpeechSocketOpening
    ) async throws -> any SpeechSocket {
        try await withThrowingTaskGroup(of: (any SpeechSocket).self) { group in
            group.addTask { [wire] in
                do {
                    return try await opening(wire.address(for: session), wire.header(key: key))
                } catch let problem as CloudSpeechProblem {
                    throw problem
                } catch {
                    throw CloudSpeechProblem.unreachable
                }
            }
            group.addTask { [patience] in
                try await Task.sleep(for: patience.toOpen)
                throw CloudSpeechProblem.unreachable
            }
            defer { group.cancelAll() }
            guard let socket = try await group.next() else { throw CloudSpeechProblem.unreachable }
            return socket
        }
    }

    // MARK: Speaking

    private func speak(_ first: AudioChunk, _ rest: AsyncStream<AudioChunk>, to socket: any SpeechSocket) async throws -> Bool {
        if !isReady { await withCheckedContinuation { waitingForReady = $0 } }
        try Task.checkCancellation()
        var pending = first.samples
        for await chunk in rest {
            pending += chunk.samples
            if pending.count >= Self.sentAtOnce {
                try await send(pending, to: socket)
                pending = []
            }
        }
        try Task.checkCancellation()
        if !pending.isEmpty { try await send(pending, to: socket) }
        isLeaving = true
        expectTheEnd(within: patience.toFinish, of: socket)
        for message in wire.farewell { try await socket.send(message) }
        return false
    }

    private func send(_ samples: [Float], to socket: any SpeechSocket) async throws {
        // Before it goes: the answer can be faster than this function.
        sent += Double(samples.count) / AudioChunk.sampleRate
        do {
            try await socket.send(wire.message(for: samples))
        } catch {
            // The other side may have said why right before it closed.
            try await Task.sleep(for: .milliseconds(200))
            throw CloudSpeechProblem.unreachable
        }
    }

    private func letSpeak() {
        isReady = true
        waitingForReady?.resume()
        waitingForReady = nil
    }

    // MARK: Listening

    private func listen(to socket: any SpeechSocket) async throws -> Bool {
        while true {
            let message: String?
            do {
                message = try await socket.receive()
            } catch {
                if isOver { return true }
                throw error as? CloudSpeechProblem ?? .unreachable
            }
            guard let message else {
                if isLeaving { return true }
                throw CloudSpeechProblem.unreachable
            }
            missed = 0
            for event in wire.read(message) where try take(event, from: socket) { return true }
        }
    }

    /// - Returns: whether nothing else comes.
    private func take(_ event: SpeechWireEvent, from socket: any SpeechSocket) throws -> Bool {
        switch event {
        case .ready:
            letSpeak()
        case .open(let text, let from, let to):
            // A little less than what was sent: the last of it was not heard yet.
            if text.isEmpty, open == nil, from == nil { heard(origin + max(0, sent - 3)) }
            show(text, from: from, to: to)
        case .settled(let text, let from, let to, let until):
            settle(text, from: time(from) ?? open?.start ?? settledEnd, to: time(to) ?? open?.end ?? origin + sent)
            if let until { heard(origin + until) }
            if isLeaving, !wire.saysGoodbye { expectTheEnd(within: patience.afterLastWords, of: socket) }
        case .ended:
            return isLeaving
        case .failed(let problem):
            // Asking for last words where there are none is an error for some.
            if isLeaving { return true }
            throw problem
        }
        return false
    }

    private func time(_ seconds: TimeInterval?) -> TimeInterval? {
        guard let seconds, seconds.isFinite else { return nil }
        return origin + min(max(seconds, 0), sent)
    }

    private func show(_ text: String, from: TimeInterval?, to: TimeInterval?) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text != open?.text ?? "" else { return }
        // Without times: a guess comes a moment after the words, and they are not older than what was settled.
        let start = time(from) ?? open?.start ?? max(settledEnd, origin + sent - 2)
        let end = max(start, time(to) ?? origin + sent)
        open = text.isEmpty ? nil : .init(text: text, start: start, end: end)
        emit(TranscriptEvent(source: source, text: text, start: start, end: end, isFinal: false))
    }

    private func settle(_ text: String, from start: TimeInterval, to end: TimeInterval) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let wasOpen = open != nil
        open = nil
        settledEnd = max(settledEnd, end)
        guard !text.isEmpty || wasOpen else { return }
        emit(TranscriptEvent(source: source, text: text, start: start, end: max(start, end), isFinal: !text.isEmpty))
    }

    // MARK: Watching

    /// A connection can go away without a word, and writing to it keeps working for minutes.
    private func watch(_ socket: any SpeechSocket) async throws -> Bool {
        while true {
            try await Task.sleep(for: patience.pulse)
            if missed >= patience.missedPulses {
                if isLeaving { return true }
                throw CloudSpeechProblem.unreachable
            }
            missed += 1
            socket.ping { Task { await self.answered() } }
        }
    }

    private func answered() { missed = 0 }

    private func expectTheEnd(within limit: Duration, of socket: any SpeechSocket) {
        farewellTimer?.cancel()
        farewellTimer = Task {
            guard (try? await Task.sleep(for: limit)) != nil else { return }
            isOver = true
            socket.close()
        }
    }
}

extension SpeechWire {
    /// Opens a connection and closes it again without sending any sound, which is how to know that a key works.
    public func test(
        key: String, within limit: Duration = .seconds(10), opening: @escaping SpeechSocketOpening
    ) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                let socket = try await opening(self.address(for: SpeechWireSession(languages: ["en"])), self.header(key: key))
                try await withTaskCancellationHandler {
                    defer { socket.close() }
                    try await greet(socket)
                } onCancel: {
                    socket.close()
                }
            }
            group.addTask {
                try await Task.sleep(for: limit)
                throw CloudSpeechProblem.unreachable
            }
            defer { group.cancelAll() }
            do {
                try await group.next()
            } catch {
                throw error as? CloudSpeechProblem ?? .unreachable
            }
        }
    }

    private func greet(_ socket: any SpeechSocket) async throws {
        if hearsOnceOpen { return }
        while let message = try await socket.receive() {
            for event in read(message) {
                switch event {
                case .ready: return
                case .failed(let problem): throw problem
                default: break
                }
            }
        }
        throw CloudSpeechProblem.unreachable
    }
}
