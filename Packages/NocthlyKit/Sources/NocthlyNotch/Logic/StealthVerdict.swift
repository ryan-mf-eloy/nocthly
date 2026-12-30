import Foundation
import NocthlyCore

/// Result of one capture method.
nonisolated enum StealthObservation: Equatable, Sendable {
    case counted(PixelCount)
    case failed
}

nonisolated enum StealthVerdict: Equatable, Sendable {
    enum Doubt: Equatable, Sendable { case notChecked, noPermission, noDisplay, captureFailed, controlMissing }

    case hidden
    case visible
    case inconclusive(Doubt)

    /// The sentinel sits on top of the control and covers part of it, so a hidden sentinel shows the
    /// control's colour in its place and never the wallpaper, which could be any colour.
    /// - Parameter sentinelArea: pixels the sentinel would fill if it were captured.
    static func evaluate(_ observations: [StealthObservation], controlArea: Int, sentinelArea: Int) -> StealthVerdict {
        var counts: [PixelCount] = []
        for case .counted(let count) in observations { counts.append(count) }

        // Seen once is seen, whatever the other methods say. A trace of 2% already counts.
        if counts.contains(where: { $0.sentinel * 50 > sentinelArea }) { return .visible }
        guard !observations.isEmpty, counts.count == observations.count else { return .inconclusive(.captureFailed) }
        guard counts.allSatisfy({ $0.control * 2 >= controlArea }) else { return .inconclusive(.controlMissing) }
        return .hidden
    }

    /// Built on demand because the reason is text in the current language.
    var status: StealthStatus {
        switch self {
        case .hidden: .hidden
        case .visible: .notGuaranteed
        case .inconclusive(let doubt): .inconclusive(reason: doubt.reason)
        }
    }
}

nonisolated extension StealthVerdict.Doubt {
    var reason: String {
        switch self {
        case .notChecked: L("Ainda não verificado.", "Not checked yet.")
        case .noPermission: L("Falta a permissão de Gravação de Tela.", "Screen Recording permission is missing.")
        case .noDisplay: L("Nenhuma tela disponível.", "No display available.")
        case .captureFailed: L("O macOS não entregou a captura.", "macOS did not deliver the capture.")
        case .controlMissing:
            L("A janela de teste não apareceu na captura.", "The test window did not show up in the capture.")
        }
    }
}

/// Remembers the verdict for each macOS build. An update can change what captures see.
nonisolated struct StealthVerdictStore {
    static let key = "NocthlyStealthVerdicts"
    let defaults: UserDefaults
    let build: String

    var verdict: StealthVerdict? {
        switch (defaults.dictionary(forKey: Self.key) as? [String: String])?[build] {
        case "hidden": .hidden
        case "visible": .visible
        default: nil
        }
    }

    /// Doubts are not stored, so the next chance to check is taken.
    func save(_ verdict: StealthVerdict) {
        let value: String
        switch verdict {
        case .hidden: value = "hidden"
        case .visible: value = "visible"
        case .inconclusive: return
        }
        var all = defaults.dictionary(forKey: Self.key) as? [String: String] ?? [:]
        all[build] = value
        defaults.set(all, forKey: Self.key)
    }
}
