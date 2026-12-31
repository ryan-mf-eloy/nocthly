import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Spotify does not give its cover, only the address of it. It is fetched from there, and only from there.
enum SpotifyCover {
    static let limit = 4 << 20

    /// `nil` for an address that is not a picture of Spotify: what the script answers is not a reason to call any server.
    static func address(_ text: String) -> URL? {
        guard let parts = URLComponents(string: text), parts.scheme == "https", parts.host == "i.scdn.co", parts.port == nil,
              parts.user == nil, parts.password == nil, parts.path.hasPrefix("/image/"), parts.query == nil
        else { return nil }
        return parts.url
    }

    #if os(macOS)
    static func load(_ address: URL) async -> Data? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 15
        configuration.httpCookieStorage = nil
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: address)
        // The default name would carry the app's and the system's versions.
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        guard let (bytes, response) = try? await session.bytes(for: request, delegate: NoRedirects()),
              let answer = response as? HTTPURLResponse, answer.statusCode == 200, answer.mimeType?.hasPrefix("image/") == true,
              answer.expectedContentLength <= limit
        else { return nil }
        var picture = Data()
        do {
            for try await byte in bytes {
                picture.append(byte)
                guard picture.count <= limit else { return nil }
            }
        } catch {
            return nil
        }
        return picture
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
        ) async -> URLRequest? { nil }
    }
    #endif
}
