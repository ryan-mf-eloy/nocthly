import Foundation
import NocthlyCore
import NocthlyDesign

/// Keeping the meetings for less time erases what is already older.
nonisolated struct MeetingShortening: Hashable, Sendable {
    var days: Int
    /// `nil` when they could not be counted.
    var count: Int?

    var question: String {
        guard let count else { return L("Apagar as reuniões mais antigas?", "Erase the older meetings?") }
        let number = count.formatted(.number.locale(AppLanguage.current.locale))
        return count == 1 ? L("Apagar 1 reunião?", "Erase 1 meeting?") : L("Apagar \(number) reuniões?", "Erase \(number) meetings?")
    }

    var consequence: String {
        L("Terminaram há mais de \(days) dias. As notas e os arquivos na sua pasta ficam. Não dá para desfazer.",
          "They ended more than \(days) days ago. The notes and the files in your folder stay. This cannot be undone.")
    }

    /// The usual ones, and the one in use when it is another.
    static func options(current: Int) -> [NOption<Int>] {
        let limited = Set([30, 90, 365, current]).filter { $0 > 0 }.sorted()
        return limited.map { NOption($0, $0 == 365 ? L("1 ano", "1 year") : L("\($0) dias", "\($0) days")) } + [NOption(0, L("Nunca", "Never"))]
    }
}
