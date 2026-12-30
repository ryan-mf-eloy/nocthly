import Foundation

/// A release version: "1.4", "v1.4.2" or "2.0.0-beta.1". A pre-release comes before its release.
public struct AppVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let numbers: [Int]
    public let prerelease: String?

    public init?(_ text: String) {
        var text = text.trimmingCharacters(in: .whitespaces)
        if text.first == "v" || text.first == "V" { text.removeFirst() }
        text = String(text.prefix { $0 != "+" })
        let parts = text.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let numbers = parts[0].split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !numbers.isEmpty, numbers.allSatisfy({ $0.map { $0 >= 0 } ?? false }) else { return nil }
        self.numbers = numbers.compactMap(\.self)
        prerelease = parts.count > 1 ? String(parts[1]) : nil
    }

    public var description: String {
        numbers.map(String.init).joined(separator: ".") + (prerelease.map { "-\($0)" } ?? "")
    }

    private func number(_ index: Int) -> Int { index < numbers.count ? numbers[index] : 0 }

    public static func == (left: AppVersion, right: AppVersion) -> Bool { !(left < right) && !(right < left) }

    public func hash(into hasher: inout Hasher) {
        var significant = numbers
        while significant.last == 0 { significant.removeLast() }
        hasher.combine(significant)
        hasher.combine(prerelease)
    }

    public static func < (left: AppVersion, right: AppVersion) -> Bool {
        for index in 0..<max(left.numbers.count, right.numbers.count) where left.number(index) != right.number(index) {
            return left.number(index) < right.number(index)
        }
        return switch (left.prerelease, right.prerelease) {
        case (nil, _): false
        case (.some, nil): true
        case (.some(let first), .some(let second)): first.compare(second, options: .numeric) == .orderedAscending
        }
    }
}

public struct AppUpdate: Hashable, Sendable {
    public var version: AppVersion
    /// Where to download it. Nocthly never installs anything by itself.
    public var pageURL: URL
    public init(version: AppVersion, pageURL: URL) {
        self.version = version
        self.pageURL = pageURL
    }
}

public protocol UpdateChecking: Sendable {
    var currentVersion: String { get }
    /// Asks the project's releases page. Only runs when the person presses the button. `nil` when up to date.
    func newerVersion() async throws -> AppUpdate?
}
