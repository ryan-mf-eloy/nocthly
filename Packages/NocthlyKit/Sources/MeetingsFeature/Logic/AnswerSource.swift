import Foundation

/// Where part of an answer came from. The service writes it as "Notion: Beta metrics".
nonisolated struct AnswerSource: Hashable, Identifiable, Sendable {
    let service: String
    let title: String
    var id: String { "\(service): \(title)" }
    /// As in the catalog of services: "Google Calendar" is "google-calendar". What is part of Nocthly was written in the
    /// language of that moment.
    var serviceID: String {
        let name = service.lowercased().replacing(" ", with: "-")
        return ["notas": "notes", "reuniões": "meetings", "agenda": "calendar"][name] ?? name
    }

    static func parse(_ sources: [String]) -> [AnswerSource] {
        var seen: Set<AnswerSource> = []
        return sources.compactMap { source in
            let parts = source.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard let service = parts.first, !service.isEmpty else { return nil }
            let title = parts.count > 1 && !parts[1].isEmpty ? parts[1] : service
            let result = AnswerSource(service: service, title: title)
            return seen.insert(result).inserted ? result : nil
        }
    }
}
