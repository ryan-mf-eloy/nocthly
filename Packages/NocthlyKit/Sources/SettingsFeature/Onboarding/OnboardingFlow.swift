import Foundation

/// The steps of the first run and how to go through them. Every step can be left without doing anything.
nonisolated struct OnboardingFlow: Equatable, Sendable {
    enum Step: String, CaseIterable, Sendable { case shortcut, ai, abilities }

    private(set) var step: Step
    private(set) var isFinished = false

    init(step: Step = .shortcut) { self.step = step }

    /// From 0.
    var index: Int { Step.allCases.firstIndex(of: step) ?? 0 }
    var canGoBack: Bool { index > 0 && !isFinished }

    /// - Parameter origin: the step whose button was pressed. A second press while the next step comes in does nothing.
    mutating func advance(from origin: Step) {
        guard origin == step, !isFinished else { return }
        if let next = neighbour(1) { step = next } else { isFinished = true }
    }

    mutating func goBack() {
        guard canGoBack, let previous = neighbour(-1) else { return }
        step = previous
    }

    /// Leaves right now, from any step.
    mutating func finish() { isFinished = true }

    private func neighbour(_ distance: Int) -> Step? {
        let all = Step.allCases, position = index + distance
        return all.indices.contains(position) ? all[position] : nil
    }
}

/// Remembers the step: macOS closes the app when Screen Recording is allowed, in the middle of the first run, and the
/// panel folds away while macOS asks.
struct OnboardingProgress {
    var load: () -> OnboardingFlow.Step?
    var save: (OnboardingFlow.Step?) -> Void

    private static let key = "onboardingStep"

    static let standard = OnboardingProgress(
        load: { UserDefaults.standard.string(forKey: key).flatMap(OnboardingFlow.Step.init) },
        save: { step in
            if let step { UserDefaults.standard.set(step.rawValue, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
    )

    /// Forgets, for scenes and tests.
    static let none = OnboardingProgress(load: { nil }, save: { _ in })
}
