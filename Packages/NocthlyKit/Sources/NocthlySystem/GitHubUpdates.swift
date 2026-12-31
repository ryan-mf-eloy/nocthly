import Foundation
import NocthlyCore

/// Reads the project's public releases page on GitHub. Sends nothing about the person or the app.
public struct GitHubUpdates: UpdateChecking {
    public enum Failure: LocalizedError {
        case unreadable
        public var errorDescription: String? {
            L("Não consegui consultar as versões. Tente de novo mais tarde.", "Could not check for new versions. Try again later.")
        }
    }

    private struct Release: Decodable {
        var tag_name: String
        var html_url: URL
    }

    private let repository: String
    public let currentVersion: String

    public init(repository: String, currentVersion: String) {
        self.repository = repository
        self.currentVersion = currentVersion
    }

    public func newerVersion() async throws -> AppUpdate? {
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else { throw Failure.unreadable }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        // GitHub asks for the name of the app. The default one would carry its version and the system's too.
        request.setValue("Nocthly", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) } catch { throw Failure.unreadable }
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: break
        // Nothing published yet.
        case 404: return nil
        default: throw Failure.unreadable
        }
        guard let release = try? JSONDecoder().decode(Release.self, from: data), release.html_url.host() == "github.com",
              let latest = AppVersion(release.tag_name), let current = AppVersion(currentVersion)
        else { throw Failure.unreadable }
        return latest > current ? AppUpdate(version: latest, pageURL: release.html_url) : nil
    }
}
