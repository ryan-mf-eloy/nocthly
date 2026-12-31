import NocthlyCore

/// What the window has to do in each phase, once the animation into it is over.
nonisolated struct NotchWindowPlan: Equatable, Sendable {
    var isVisible: Bool
    /// The panel is the key window, and keys such as Esc are watched. Only while the keyboard is lent to it.
    var takesKeyboard: Bool
    /// Clicks inside the shape reach it. Needs the pointer to be followed.
    var takesPointer: Bool

    init(phase: NotchPhase, hasKeyboard: Bool, hasPhysicalNotch: Bool, activityTakesPointer: (LiveActivity) -> Bool) {
        switch phase {
        case .disguised:
            isVisible = hasPhysicalNotch
            takesKeyboard = false
            takesPointer = false
        case .compact(let activity):
            isVisible = true
            takesKeyboard = false
            takesPointer = activityTakesPointer(activity)
        case .peek:
            isVisible = true
            takesKeyboard = false
            takesPointer = true
        case .expanded:
            isVisible = true
            takesKeyboard = hasKeyboard
            takesPointer = true
        }
    }
}
