import Foundation

/// The licence of something Nocthly is made with.
nonisolated struct Licence: Identifiable, Equatable, Sendable {
    var name: String
    /// "MIT", "Apache-2.0"…
    var kind: String
    /// In full. Empty for what does not come inside the app.
    var texts: [String]
    var page: URL?
    var id: String { name }
}

nonisolated enum Licences {
    /// The file that `scripts/notices.sh` makes: a rule, "package: file", another rule, and the text.
    /// - Parameter text: `nil` when the file is not there, as in the snapshots. The names are still known then.
    static func read(_ text: String?) -> [Licence] {
        var found: [Licence] = []
        for (heading, body) in sections(of: text ?? "") {
            let package = heading.split(separator: ":", maxSplits: 1).first.map(String.init) ?? heading
            let known = ThirdParty.all.first { $0.package == package }
            let name = known?.name ?? package
            if let index = found.firstIndex(where: { $0.name == name }) {
                found[index].texts.append(body)
            } else {
                found.append(Licence(name: name, kind: known?.license ?? kind(of: body), texts: [body], page: known?.url))
            }
        }
        found += ThirdParty.all.filter { known in !found.contains { $0.name == known.name } }
            .map { Licence(name: $0.name, kind: $0.license, texts: [], page: $0.url) }
        return found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    @concurrent
    static func load(_ url: URL?) async -> [Licence] { read(url.flatMap { try? String(contentsOf: $0, encoding: .utf8) }) }

    static var file: URL? { Bundle.main.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "txt") }

    private static func sections(of text: String) -> [(heading: String, body: String)] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        func isRule(_ index: Int) -> Bool { lines.indices.contains(index) && lines[index].count >= 40 && lines[index].allSatisfy { $0 == "=" } }
        let starts = lines.indices.filter { isRule($0) && isRule($0 + 2) }
        return starts.enumerated().map { position, start in
            let end = position + 1 < starts.count ? starts[position + 1] : lines.endIndex
            let body = lines[(start + 3)..<end].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            return (String(lines[start + 1]), body)
        }
    }

    private static func kind(of text: String) -> String {
        if text.contains("Apache License") { return "Apache-2.0" }
        if text.contains("SIL OPEN FONT LICENSE") { return "OFL-1.1" }
        if text.contains("Redistribution and use in source and binary forms") { return "BSD" }
        if text.contains("Permission is hereby granted, free of charge") { return "MIT" }
        return ""
    }
}
