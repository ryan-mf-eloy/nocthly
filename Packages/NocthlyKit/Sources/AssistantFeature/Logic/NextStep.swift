import Foundation
import NocthlyCore

/// What an answer offers to do next, read from its last sentence. One click says yes.
nonisolated struct NextStep: Hashable, Sendable {
    /// "Reserve 16h hoje"
    var title: String
    /// What is asked. The same words, so nothing goes that was not on the button.
    var question: String

    /// Ways of offering, up to where what is offered starts.
    private static let offers = [
        "quer que eu já ", "quer que eu ", "gostaria que eu ", "deseja que eu ", "posso já ", "posso ", "devo ",
        "would you like me to ", "do you want me to ", "want me to ", "should i ", "shall i ",
    ]
    /// What people say to be kind at the end. There is nothing to do in it.
    private static let courtesies = ["alguma coisa", "algo mais", "outra coisa", "anything else", "something else", "anything more"]
    private static let longest = 56

    init?(answer: String) {
        let line = answer.split(whereSeparator: \.isNewline).last { $0.contains { !$0.isWhitespace } }
        guard let plain = line?.filter({ !"*_`".contains($0) }).trimmingCharacters(in: .whitespaces), plain.hasSuffix("?") else { return nil }
        // The last sentence. A full stop inside a number or a name has no space after it.
        let sentence = String(plain.dropLast()).replacing(/^.*[.!?:;]\s+/, with: "")
        guard let offer = Self.offers.first(where: { sentence.lowercased().hasPrefix($0) }) else { return nil }
        let step = sentence.dropFirst(offer.count).trimmingCharacters(in: .whitespaces)
        // Two offers in one question have no single yes.
        guard step.count > 2, step.count <= Self.longest, !step.contains(" ou "), !step.contains(" or ") else { return nil }
        guard !Self.courtesies.contains(where: step.lowercased().contains) else { return nil }
        title = step.prefix(1).uppercased() + step.dropFirst()
        question = L("Sim. \(title).", "Yes. \(title).")
    }
}
