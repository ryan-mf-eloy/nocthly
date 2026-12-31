import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import NocthlyCore
import Testing
@testable import NocthlyClipboard

/// Sites made up for a test. An address nobody made up does not answer.
final class FakeSites: Sendable {
    struct Answer: Sendable {
        var status = 200
        var headers = ["content-type": "text/html; charset=utf-8"]
        var body: [Data] = []
        /// Waits until it is told to stop.
        var hangs = false

        static func page(_ html: String) -> Self { Self(body: [Data(html.utf8)]) }
        static func to(_ place: String, status: Int = 302) -> Self { Self(status: status, headers: ["location": place]) }
        static func picture(_ data: Data, type: String = "image/png") -> Self { Self(headers: ["content-type": type], body: [data]) }
        static let hanging = Self(hangs: true)
    }

    private struct State {
        var answers: [String: Answer]
        var requests: [URLRequest] = []
        var names: [String] = []
        /// How much of each answer was taken.
        var pieces: [String: Int] = [:]
        var open = 0
        var waiting = 0
        var most = 0
    }

    private let state: MutexBox<State>
    /// Names that lead inside this network.
    private let inside: Set<String>

    init(_ answers: [String: Answer] = [:], inside: Set<String> = []) {
        state = MutexBox(State(answers: answers))
        self.inside = inside
    }

    var requests: [URLRequest] { state.withLock { $0.requests } }
    var asked: [String] { requests.compactMap { $0.url?.absoluteString } }
    var names: [String] { state.withLock { $0.names } }
    var open: Int { state.withLock { $0.open } }
    var waiting: Int { state.withLock { $0.waiting } }
    /// The most that were asked at the same time.
    var most: Int { state.withLock { $0.most } }
    func pieces(of address: String) -> Int { state.withLock { $0.pieces[address] ?? 0 } }
    func set(_ address: String, _ answer: Answer) { state.withLock { $0.answers[address] = answer } }

    func fetcher(
        wait: @escaping @Sendable (TimeInterval) async throws -> Void = { _ in try await Task.sleep(for: .seconds(600)) },
        shrink: @escaping @Sendable (Data) -> Data? = { Data("small ".utf8) + $0 }
    ) -> LinkFetcher {
        LinkFetcher(
            connect: { [self] in
                state.withLock { $0.open += 1 }
                return Wire(sites: self)
            },
            check: { [self] name in
                state.withLock { $0.names.append(name) }
                if inside.contains(name) { throw HostLookup.Failure.notPublic }
            },
            wait: wait, shrink: shrink
        )
    }

    private struct Wire: LinkWire {
        let sites: FakeSites

        func send(_ request: URLRequest, receive: @escaping @Sendable (LinkArrival) -> Bool) async throws {
            let address = request.url?.absoluteString ?? ""
            let answer = sites.state.withLock { state in
                state.requests.append(request)
                return state.answers[address]
            }
            guard let answer else { throw URLError(.cannotConnectToHost) }
            if answer.hangs {
                sites.state.withLock { state in
                    state.waiting += 1
                    state.most = max(state.most, state.waiting)
                }
                defer { sites.state.withLock { $0.waiting -= 1 } }
                while true { try await Task.sleep(for: .seconds(600)) }
            }
            guard receive(.head(status: answer.status, headers: answer.headers)) else { return }
            for piece in answer.body {
                sites.state.withLock { $0.pieces[address, default: 0] += 1 }
                guard receive(.body(piece)) else { return }
            }
        }

        func close() { sites.state.withLock { $0.open -= 1 } }
    }
}

/// Keeps what the sites said in memory.
final class FakePreviews: LinkPreviewsRepository {
    private let kept = MutexBox<[UUID: LinkPreview]>([:])
    private let gone: MutexBox<Set<UUID>> = MutexBox([])

    var all: [UUID: LinkPreview] { kept.withLock { $0 } }
    func remove(_ clip: UUID) { gone.withLock { _ = $0.insert(clip) } }

    func previews(of clips: [UUID]) async throws -> [UUID: LinkPreview] { all.filter { clips.contains($0.key) } }

    func save(_ preview: LinkPreview, picture: Data?, of clip: UUID) async throws -> LinkPreview? {
        guard !gone.withLock({ $0.contains(clip) }) else { return nil }
        var preview = preview
        if picture != nil { preview.imageURL = URL(filePath: "/clips/\(clip)") }
        kept.withLock { $0[clip] = preview }
        return preview
    }
}

/// Waits for something that will happen, for as long as a slow machine may need.
func eventually(_ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation, _ condition: () async -> Bool) async {
    for _ in 0..<6_000 {
        if await condition() { return }
        try? await Task.sleep(for: .milliseconds(5))
    }
    Issue.record(comment ?? "it never happened", sourceLocation: sourceLocation)
}
