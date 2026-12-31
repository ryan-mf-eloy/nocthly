import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import NocthlyCore

/// Asks one page how it presents itself, as a stranger would: no cookies, no account, no mention of where the link came from.
struct LinkFetcher: Sendable {
    enum Limit {
        /// For a page with all the places it sends to, and the same again for its picture.
        static let seconds: TimeInterval = 5
        static let redirects = 5
        /// What the page unfolds to, not what travels. Most heads are over long before this.
        static let page = 1 << 20
        static let picture = 6 << 20
    }

    enum Answer: Equatable, Sendable {
        case page(LinkPreview, picture: Data?)
        /// It has nothing to show, and will not have it in a minute either.
        case nothing
        /// The network, or a site with a problem of its own. It may answer another time.
        case unreachable
    }

    /// A new one for each preview.
    var connect: @Sendable () -> any LinkWire = { LinkSession() }
    /// Throws when a name does not lead to the internet.
    var check: @Sendable (String) async throws -> Void = HostLookup.check
    var wait: @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    /// Draws a picture again, small. `nil` when it is none, or of a kind that can do more than be seen.
    let shrink: @Sendable (Data) -> Data?

    @concurrent func ask(_ address: LinkAddress) async throws -> Answer {
        let wire = connect()
        defer { wire.close() }
        guard let page = try await withLimit({ try await read(address, on: wire) }) else { return .unreachable }
        switch page {
        case .failure(let answer): return answer
        case .success(let facts):
            guard facts.title != nil || facts.summary != nil || !facts.pictures.isEmpty else { return .nothing }
            let picture = facts.pictures.isEmpty ? nil : try await picture(facts.pictures, on: wire)
            let preview = LinkPreview(title: facts.title, summary: facts.summary, siteName: facts.siteName)
            return preview.isEmpty && picture == nil ? .nothing : .page(preview, picture: picture)
        }
    }

    /// What is asked for. Anything else is left where it is.
    private enum Kind: Sendable {
        case page, picture

        var accepts: String { self == .page ? "text/html,application/xhtml+xml" : "image/png,image/jpeg,image/webp,image/gif" }

        func allows(_ headers: [String: String]) -> Bool {
            let type = headers["content-type"]?.prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces).lowercased()
            return switch self {
            case .page: type.map { ["text/html", "application/xhtml+xml"].contains($0) } ?? true
            case .picture: type != "image/svg+xml" && (headers["content-length"].flatMap(Int.init) ?? 0) <= Limit.picture
            }
        }

        /// Where a site sends has to be as good as where it was asked.
        func address(_ text: String) -> LinkAddress? { self == .page ? LinkAddress(page: text) : LinkAddress(picture: text) }
    }

    // MARK: Page

    private enum Page: Sendable {
        case success(PageFacts)
        case failure(Answer)
    }

    private func read(_ address: LinkAddress, on wire: any LinkWire) async throws -> Page {
        let progress = MutexBox((head: PageHead(), size: 0))
        let answer = try await follow(address, for: .page, on: wire) { data in
            progress.withLock { progress in
                progress.head.add(data)
                progress.size += data.count
                return !progress.head.isOver && progress.size < Limit.page
            }
        }
        guard let answer else { return .failure(.nothing) }
        guard answer.isGood else { return .failure(answer.status >= 500 || [408, 425, 429].contains(answer.status) ? .unreachable : .nothing) }
        let head = progress.withLock { progress in
            progress.head.finish()
            return progress.head
        }
        return .success(PageFacts(head, asked: address, address: answer.address, charset: PageHead.charset(in: answer.headers["content-type"] ?? "")))
    }

    // MARK: Picture

    /// Without it the page still has something to show, so nothing that goes wrong here is told.
    private func picture(_ addresses: [LinkAddress], on wire: any LinkWire) async throws -> Data? {
        let found = try await withLimit { () -> Data? in
            for address in addresses {
                let picture = MutexBox(Data())
                let answer = try? await follow(address, for: .picture, on: wire) { data in
                    picture.withLock { picture in
                        picture.append(data)
                        return picture.count <= Limit.picture
                    }
                }
                try Task.checkCancellation()
                let data = picture.withLock { $0 }
                if answer?.isGood == true, !data.isEmpty, data.count <= Limit.picture, let small = shrink(data) { return small }
            }
            return nil
        }
        return found ?? nil
    }

    // MARK: Requests

    private struct Reply: Sendable {
        var address: LinkAddress
        var status: Int
        var headers: [String: String]
        var isGood: Bool { (200..<300).contains(status) }
    }

    /// Goes where the site sends, looking at each place before going there.
    /// - Parameter receive: what arrives from the last place, when it is what was asked for.
    /// - Returns: `nil` when it sends somewhere that is not to be opened, or in circles.
    private func follow(_ address: LinkAddress, for kind: Kind, on wire: any LinkWire, receive: @escaping @Sendable (Data) -> Bool) async throws -> Reply? {
        var address = address
        for _ in 0...Limit.redirects {
            try await check(address.host)
            let head = MutexBox<Reply?>(nil), place = address
            try await wire.send(Self.request(address, for: kind)) { arrival in
                switch arrival {
                case .head(let status, let headers):
                    let reply = Reply(address: place, status: status, headers: headers)
                    head.withLock { $0 = reply }
                    return reply.isGood && kind.allows(headers)
                case .body(let data): return receive(data)
                }
            }
            guard let reply = head.withLock({ $0 }) else { throw URLError(.badServerResponse) }
            guard [301, 302, 303, 307, 308].contains(reply.status), let target = reply.headers["location"] else { return reply }
            guard let next = LinkAddress.resolving(target, from: address.url).flatMap({ kind.address($0.absoluteString) }) else { return nil }
            address = next
        }
        return nil
    }

    /// Says what it is and nothing else: not the name of the app, of the Mac or of the person.
    static let userAgent = "Mozilla/5.0 (compatible; LinkPreview)"

    private static func request(_ address: LinkAddress, for kind: Kind) -> URLRequest {
        var request = URLRequest(url: address.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: Limit.seconds)
        request.httpShouldHandleCookies = false
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(kind.accepts, forHTTPHeaderField: "Accept")
        // Otherwise the system sends all the languages of the Mac, in order.
        request.setValue(AppLanguage.current.rawValue, forHTTPHeaderField: "Accept-Language")
        return request
    }

    // MARK: Time

    /// `nil` when it did not work in time. Only being told to stop is an error here.
    private func withLimit<Value: Sendable>(_ work: @escaping @Sendable () async throws -> Value) async throws -> Value? {
        let result = await withTaskGroup(of: Value?.self) { group in
            group.addTask { try? await work() }
            group.addTask { [wait] in
                try? await wait(Limit.seconds)
                return nil
            }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
        try Task.checkCancellation()
        return result
    }
}
