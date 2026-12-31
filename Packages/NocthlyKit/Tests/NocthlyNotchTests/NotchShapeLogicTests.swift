import CoreGraphics
import Foundation
import NocthlyCore
import Testing
@testable import NocthlyNotch

private let notch = CGSize(width: 185, height: 32)
private let peek = Peek(symbol: "bell", title: "t")

@Suite("Shape metrics")
struct NotchMetricsTests {
    @Test func disguiseNeverLeavesTheHousing() {
        let metrics = NotchMetrics(phase: .disguised, notch: notch, isPhysical: true)
        #expect(metrics.width == notch.width)
        #expect(metrics.height == notch.height)
    }

    @Test func disguiseIsNothingWithoutAHousing() {
        #expect(NotchMetrics(phase: .disguised, notch: notch, isPhysical: false).height == 0)
    }

    @Test(arguments: [
        NotchPhase.expanded(.home), .expanded(.meetings(meeting: nil)), .peek(peek), .compact(.recording(startedAt: .now)),
    ])
    func contentGetsTheWholeWidthOfItsLayout(phase: NotchPhase) {
        let metrics = NotchMetrics(phase: phase, notch: notch, isPhysical: true)
        #expect(metrics.bodyWidth == NotchLayout.size(for: phase, notch: notch).width)
        #expect(metrics.height == NotchLayout.size(for: phase, notch: notch).height)
    }

    @Test func overshootNeverDrawsANegativeSize() {
        let drawable = NotchMetrics(width: -3, height: -0.5, topRadius: -1, bottomRadius: 4).drawable
        #expect(drawable == NotchMetrics(width: 0, height: 0, topRadius: 0, bottomRadius: 4))
    }

    @Test func everyPanelAndItsNavigationFitTheCanvas() {
        for tab in NotchRoute.Tab.allCases {
            let metrics = NotchMetrics(phase: .expanded(NotchRoute(tab: tab)), notch: notch, isPhysical: true)
            #expect(metrics.width * 1.05 < NotchLayout.canvas.width)
            #expect(metrics.height * 1.15 + NotchHitRegion.navigationGap + 60 < NotchLayout.canvas.height)
        }
    }
}

@Suite("Hit region")
struct NotchHitRegionTests {
    // Screen of 1512 × 982 with the canvas hanging from its top edge, centred at x = 756.
    let region = NotchHitRegion(
        canvas: CGRect(x: 306, y: 242, width: 900, height: 740),
        shape: NotchMetrics(width: 696, height: 232, topRadius: 18, bottomRadius: 30),
        navigation: CGSize(width: 240, height: 36)
    )

    @Test(arguments: [
        (CGPoint(x: 756, y: 982), true, "top row of the screen"),
        (CGPoint(x: 756, y: 983), false, "above the screen"),
        (CGPoint(x: 756, y: 751), true, "bottom edge of the panel"),
        (CGPoint(x: 756, y: 745), false, "gap above the navigation"),
        (CGPoint(x: 756, y: 720), true, "navigation"),
        (CGPoint(x: 880, y: 720), false, "beside the navigation"),
        (CGPoint(x: 756, y: 690), false, "below the navigation"),
        (CGPoint(x: 427, y: 850), true, "left side"),
        (CGPoint(x: 425, y: 850), false, "left of the panel"),
        (CGPoint(x: 1085, y: 850), true, "right side"),
        (CGPoint(x: 1087, y: 850), false, "right of the panel"),
        (CGPoint(x: 427, y: 751), false, "cut by the rounded corner"),
        (CGPoint(x: 440, y: 765), true, "inside the rounded corner"),
        (CGPoint(x: 320, y: 300), false, "empty part of the window"),
    ])
    func contains(point: CGPoint, expected: Bool, place: String) {
        #expect(region.contains(point) == expected, "\(place)")
    }

    @Test func nothingToHitWithoutAShape() {
        var empty = region
        empty.shape.height = 0
        empty.navigation = nil
        #expect(!empty.contains(CGPoint(x: 756, y: 982)))
    }

    @Test func navigationNotMeasuredYetTakesNothing() {
        var region = region
        region.navigation = .zero
        #expect(!region.contains(CGPoint(x: 756, y: 740)))
    }
}

@Suite("Motion")
struct NotchMotionTests {
    let meeting = LiveActivity.meeting(id: UUID(), startedAt: .now)
    let recording = LiveActivity.recording(startedAt: .now)

    @Test func eachTransitionHasItsSpring() {
        func motion(_ old: NotchPhase, _ new: NotchPhase) -> NotchMotion? {
            .between(old, new, reducesMotion: false)
        }
        #expect(motion(.disguised, .expanded(.home)) == .open)
        #expect(motion(.compact(meeting), .expanded(.home)) == .open)
        #expect(motion(.peek(peek), .expanded(.home)) == .open)
        #expect(motion(.expanded(.home), .disguised) == .close)
        #expect(motion(.expanded(.home), .compact(meeting)) == .close)
        #expect(motion(.expanded(.home), .peek(peek)) == .close)
        #expect(motion(.compact(meeting), .disguised) == .close)
        #expect(motion(.expanded(.home), .expanded(.settings(.general))) == .route)
        #expect(motion(.disguised, .compact(meeting)) == .compact)
        #expect(motion(.compact(meeting), .compact(recording)) == .compact)
        #expect(motion(.compact(meeting), .peek(peek)) == .compact)
        #expect(motion(.disguised, .disguised) == nil)
    }

    @Test func detailsOfTheSameScreenAreItsOwnBusiness() {
        let list = NotchPhase.expanded(.notes(note: nil)), note = NotchPhase.expanded(.notes(note: UUID()))
        #expect(NotchMotion.between(list, note, reducesMotion: false) == nil)
        #expect(list.contentKey == note.contentKey)
        let first = LiveActivity.agentWorking(conversation: UUID(), label: "a")
        let second = LiveActivity.agentWorking(conversation: UUID(), label: "b")
        #expect(NotchMotion.between(.compact(first), .compact(second), reducesMotion: false) == nil)
    }

    @Test func reducedMotionOnlyFades() {
        #expect(NotchMotion.between(.disguised, .expanded(.home), reducesMotion: true) == .fade)
        #expect(NotchMotion.between(.expanded(.home), .disguised, reducesMotion: true) == .fade)
        #expect(NotchMotion.fade.spring == nil)
        let list = NotchPhase.expanded(.notes(note: nil)), note = NotchPhase.expanded(.notes(note: UUID()))
        #expect(NotchMotion.between(list, note, reducesMotion: true) == nil)
    }

    @Test(arguments: NotchMotion.allCases)
    func settlesOnlyWhenTheSpringIsStill(motion: NotchMotion) {
        #expect(motion.settleTime < 0.7)
        guard let spring = motion.spring else {
            #expect(motion.settleTime > NotchMotion.fadeDuration)
            return
        }
        let decay = exp(-spring.damping * 2 * .pi / spring.response * motion.settleTime)
        // Less than half a point on the largest change of size there is.
        #expect(decay * 640 < 0.5)
        #expect(NotchMotion.contentExit < motion.settleTime)
    }

    @Test func screensSlideTheWayTheBarIsFollowed() {
        let tabs = NotchRoute.Tab.allCases
        let first = NotchPhase.expanded(NotchRoute(tab: tabs[0])), last = NotchPhase.expanded(NotchRoute(tab: tabs[tabs.count - 1]))
        #expect(NotchMotion.direction(from: first, to: last) == 1)
        #expect(NotchMotion.direction(from: last, to: first) == -1)
        #expect(NotchMotion.direction(from: first, to: first) == 0)
        #expect(NotchMotion.direction(from: .disguised, to: last) == 0)
        #expect(NotchMotion.direction(from: .expanded(.onboarding), to: first) == 0)
    }

    @Test func theShapeFollowsTheHeightAScreenAsksFor() {
        let metrics = NotchMetrics(phase: .expanded(.home), notch: notch, isPhysical: true, panelHeight: 384)
        #expect(metrics.height == 384)
        #expect(NotchMetrics(phase: .peek(peek), notch: notch, isPhysical: true, panelHeight: 384).height != 384)
    }

    @Test func navigationSkipsTheFirstRun() {
        #expect(NotchPhase.expanded(.home).hasNavigation)
        #expect(!NotchPhase.expanded(.onboarding).hasNavigation)
        #expect(!NotchPhase.peek(peek).hasNavigation)
    }
}

@Suite("Window plan")
struct NotchWindowPlanTests {
    func plan(_ phase: NotchPhase, keyboard: Bool = false, physical: Bool = true) -> NotchWindowPlan {
        NotchWindowPlan(phase: phase, hasKeyboard: keyboard, hasPhysicalNotch: physical) { activity in
            if case .recording = activity { true } else { false }
        }
    }

    @Test func disguisedWatchesNothing() {
        for physical in [true, false] {
            let plan = plan(.disguised, physical: physical)
            #expect(plan.isVisible == physical)
            #expect(!plan.takesKeyboard)
            #expect(!plan.takesPointer)
        }
    }

    @Test func theKeyboardOnlyComesOnLoan() {
        #expect(!plan(.expanded(.home)).takesKeyboard)
        #expect(plan(.expanded(.home)).takesPointer)
        #expect(plan(.expanded(.home), keyboard: true).takesKeyboard)
        #expect(!plan(.peek(peek)).takesKeyboard)
        #expect(!plan(.compact(.recording(startedAt: .now))).takesKeyboard)
    }

    @Test func noticesAndTheStopButtonCanBeClicked() {
        #expect(plan(.peek(peek)).takesPointer)
        #expect(plan(.compact(.recording(startedAt: .now))).takesPointer)
        #expect(!plan(.compact(.meeting(id: UUID(), startedAt: .now))).takesPointer)
    }
}
