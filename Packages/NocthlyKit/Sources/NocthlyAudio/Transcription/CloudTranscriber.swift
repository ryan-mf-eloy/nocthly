import Foundation
import NocthlyCore

/// Sends the audio to a service on the internet and reads its answers, with the person's own key.
struct CloudTranscriber: TranscriptionEngine {
    let wire: any SpeechWire
    /// The language of the meeting first.
    let languages: [String]
    let secrets: any SecretStore
    var opening: SpeechSocketOpening = { try await SpeechWebSocket.open($0, header: $1) }

    var isInstalled: Bool { true }
    func install(progress: @escaping @Sendable (Double?) -> Void) {}
    /// Nothing is said to the service before the first sound.
    func prepare() {}

    func transcribe(
        _ chunks: AsyncStream<AudioChunk>, from source: AudioSource, favouring vocabulary: [String],
        heard: @escaping @Sendable (TimeInterval) -> Void, emit: @escaping @Sendable (TranscriptionUpdate) -> Void
    ) async throws {
        guard let name = wire.engine.secretKey, let key = try? secrets.secret(for: name), !key.isEmpty else {
            throw CloudSpeechProblem.noKey
        }
        try await SpeechConversation(with: wire, about: source, heard: heard) { emit(.transcript($0)) }.run(
            chunks, session: SpeechWireSession(languages: languages, vocabulary: vocabulary), key: key, opening: opening
        )
    }
}

/// A WebSocket that exists once it is open, and says why when it does not open.
struct SpeechWebSocket: SpeechSocket {
    private let session: URLSession
    private let task: URLSessionWebSocketTask

    static func open(_ address: URL, header: (name: String, value: String)) async throws -> any SpeechSocket {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        // Counts from one message to the next, and nobody has to speak. `SpeechConversation` watches the connection.
        configuration.timeoutIntervalForRequest = 24 * 3600
        let handshake = Handshake()
        let session = URLSession(configuration: configuration, delegate: handshake, delegateQueue: nil)
        var request = URLRequest(url: address)
        request.setValue(header.value, forHTTPHeaderField: header.name)
        let task = session.webSocketTask(with: request)
        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    handshake.wait(continuation)
                    task.resume()
                }
            } onCancel: {
                task.cancel()
            }
        } catch {
            session.invalidateAndCancel()
            throw error
        }
        return SpeechWebSocket(session: session, task: task)
    }

    func send(_ message: SpeechWireMessage) async throws {
        switch message {
        case .data(let data): try await task.send(.data(data))
        case .text(let text): try await task.send(.string(text))
        }
    }

    func receive() async throws -> String? {
        do {
            switch try await task.receive() {
            case .string(let text): return text
            case .data(let data): return String(decoding: data, as: UTF8.self)
            @unknown default: return ""
            }
        } catch {
            if task.closeCode == .normalClosure { return nil }
            throw error
        }
    }

    func ping(_ answered: @escaping @Sendable () -> Void) {
        task.sendPing { error in
            if error == nil { answered() }
        }
    }

    func close() {
        task.cancel(with: .normalClosure, reason: nil)
        session.finishTasksAndInvalidate()
    }
}

/// Waits for the answer to the request that opens a connection.
private final class Handshake: NSObject, URLSessionWebSocketDelegate {
    private struct State {
        var result: Result<Void, CloudSpeechProblem>?
        var waiting: CheckedContinuation<Void, any Error>?
    }

    private let state = MutexBox(State())

    func wait(_ continuation: CheckedContinuation<Void, any Error>) {
        let result = state.withLock { state in
            if state.result == nil { state.waiting = continuation }
            return state.result
        }
        if let result { continuation.resume(with: result.mapError { $0 }) }
    }

    /// The first answer counts. What happens to an open connection is seen by whoever reads from it.
    private func settle(_ result: Result<Void, CloudSpeechProblem>) {
        let waiting = state.withLock { state in
            defer { state.waiting = nil }
            state.result = state.result ?? result
            return state.waiting
        }
        waiting?.resume(with: result.mapError { $0 })
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        settle(.success(()))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        settle(.failure(CloudSpeechProblem(status: (task.response as? HTTPURLResponse)?.statusCode)))
    }

    /// Redirects are refused: following one would take the key to another address.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
