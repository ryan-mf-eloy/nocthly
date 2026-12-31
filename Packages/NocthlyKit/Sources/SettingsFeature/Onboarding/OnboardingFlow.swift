import Foundation

/// The steps of the first run and how to go through them. Every step can be left without doing anything.
nonisolated struct OnboardingFlow: Equatable, Sendable {
    enum Step: String, CaseIterable, Sendable {
        case welcome, shortcut, ai, name, permissions, stealth
        /// Not counted as a step: says goodbye and how to come back.
        case done
    }

    private(set) var step: Step
    /// Which way the last move went, for the animation.
    private(set) var isForward = true
    private(set) var isFinished = false

    init(step: Step = .welcome) { self.step = step }

    static let counted = Step.allCases.filter { $0 != .done }

    /// From 1, or `nil` at the end.
    var number: Int? { Self.counted.firstIndex(of: step).map { $0 + 1 } }
    var canGoBack: Bool { step != .welcome && !isFinished }

    /// - Parameter origin: the step whose button was pressed. A second press while the next step comes in does nothing.
    mutating func advance(from origin: Step) {
        guard origin == step, !isFinished else { return }
        isForward = true
        if let next = neighbour(1) { step = next } else { isFinished = true }
    }

    mutating func goBack(from origin: Step) {
        guard origin == step, canGoBack, let previous = neighbour(-1) else { return }
        isForward = false
        step = previous
    }

    /// Leaves right now, from any step.
    mutating func finish() { isFinished = true }

    private func neighbour(_ distance: Int) -> Step? {
        let all = Step.allCases
        guard let index = all.firstIndex(of: step), all.indices.contains(index + distance) else { return nil }
        return all[index + distance]
    }
}

/// Remembers the step: macOS closes the app when Screen Recording is allowed, in the middle of the first run.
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
