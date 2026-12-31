import CoreGraphics
import Foundation
import NocthlyCore
import Testing
@testable import NocthlyNotch

@Suite("Pulling the closed notch")
struct NotchPullTests {
    /// Fingers down and to the right when positive, 1/60 s apart, with the choices of the person and what they mean undone.
    private func moves(_ total: CGSize, steps: Int = 20, isNatural: Bool = true) -> [FingerMove] {
        let sign: CGFloat = isNatural ? 1 : -1
        return (0..<steps).map { step in
            FingerMove(
                phase: step == 0 ? .began : .moved, deltaX: sign * total.width / CGFloat(steps),
                deltaY: sign * total.height / CGFloat(steps), isInverted: isNatural, isPrecise: true, time: Double(step) / 60
            )
        }
    }

    private func end(_ phase: FingerMove.Phase = .ended, at time: TimeInterval) -> FingerMove {
        FingerMove(phase: phase, deltaX: 0, deltaY: 0, isInverted: true, isPrecise: true, time: time)
    }

    private func answers(_ moves: [FingerMove]) -> [NotchPull.Answer] {
        var pull = NotchPull()
        return moves.map { pull.take($0) }
    }

    private func drops(_ answers: [NotchPull.Answer]) -> [CGFloat] {
        answers.compactMap { if case .drop(let distance, _, _) = $0 { distance } else { nil } }
    }

    private func ticks(_ answers: [NotchPull.Answer]) -> Int {
        answers.count { if case .drop(_, _, ticks: true) = $0 { true } else { false } }
    }

    @Test(arguments: [true, false])
    func twoFingersDownOpenWhateverIsNatural(isNatural: Bool) {
        let answers = answers(moves(CGSize(width: 4, height: 90), isNatural: isNatural) + [end(at: 0.35)])
        #expect(answers.last == .open)
        #expect(ticks(answers) == 1)
        #expect(self.answers(moves(CGSize(width: 0, height: -90), isNatural: isNatural) + [end(at: 0.35)]).allSatisfy { $0 == .nothing })
    }

    @Test func theNotchFollowsTheFingersAndGetsHeavier() throws {
        let short = try #require(drops(answers(moves(CGSize(width: 0, height: 24)))).last)
        #expect(short > 22 && short <= 24, "one to one at the start")
        let long = try #require(drops(answers(moves(CGSize(width: 0, height: 400)))).last)
        #expect(long > 130 && long < PanelSwipe.reach)
        let all = drops(answers(moves(CGSize(width: 0, height: 400))))
        #expect(all == all.sorted())
    }

    @Test func leavingEarlyTakesItBack() {
        let slow = moves(CGSize(width: 0, height: 40), steps: 60)
        #expect(answers(slow + [end(at: 1)]).last == .letGo)
        #expect(ticks(answers(slow)) == 0)
    }

    @Test func aFlickOpens() {
        #expect(answers(moves(CGSize(width: 0, height: 42), steps: 3) + [end(at: 0.05)]).last == .open)
    }

    /// Quick at first, but the fingers stopped to think, and then left.
    @Test func restingAfterAFlickIsNotAFlick() {
        #expect(answers(moves(CGSize(width: 0, height: 42), steps: 3) + [end(at: 1)]).last == .letGo)
    }

    @Test func comingBackUpCancels() {
        var pull = NotchPull()
        for move in moves(CGSize(width: 0, height: 90)) { _ = pull.take(move) }
        var back: [NotchPull.Answer] = []
        for step in 1...20 {
            back.append(pull.take(FingerMove(
                phase: .moved, deltaX: 0, deltaY: -4, isInverted: true, isPrecise: true, time: 0.4 + Double(step) / 60
            )))
        }
        #expect(ticks(back) == 0)
        #expect(pull.take(end(at: 0.8)) == .letGo)
    }

    /// The hand trembles right where it becomes enough.
    @Test func aTremblingHandTicksOnce() {
        var pull = NotchPull()
        var answers = moves(CGSize(width: 0, height: 57)).map { pull.take($0) }
        for step in 0..<12 {
            answers.append(pull.take(FingerMove(
                phase: .moved, deltaX: 0, deltaY: step.isMultiple(of: 2) ? -4 : 4, isInverted: true, isPrecise: true,
                time: 0.4 + Double(step) / 60
            )))
        }
        #expect(ticks(answers) == 1)
    }

    @Test func theSystemMayTakeTheFingersAway() {
        #expect(answers(moves(CGSize(width: 0, height: 120)) + [end(.cancelled, at: 0.35)]).last == .letGo)
    }

    @Test(arguments: [CGSize(width: 120, height: 10), CGSize(width: -120, height: 60), CGSize(width: 90, height: 80)])
    func sidewaysNeverOpens(total: CGSize) {
        // It started sideways, so going down afterwards is not a pull either.
        let down = moves(CGSize(width: 0, height: 200)).dropFirst().map {
            var move = $0
            move.time += 0.4
            return move
        }
        #expect(answers(moves(total) + down + [end(at: 0.8)]).allSatisfy { $0 == .nothing })
    }

    @Test func inertiaNeverOpens() {
        let inertia = (0..<60).map {
            FingerMove(phase: .inertia, deltaX: 0, deltaY: 40, isInverted: true, isPrecise: true, time: Double($0) / 60)
        }
        #expect(answers(inertia).allSatisfy { $0 == .nothing })
        // Nor does it help a movement that was too short.
        #expect(answers(moves(CGSize(width: 0, height: 20), steps: 40) + [end(at: 0.7)] + inertia).last == .nothing)
    }

    @Test func twoFingersThatOnlyRestAreNothing() {
        #expect(answers([end(.resting, at: 0), end(.cancelled, at: 1)]) == [.nothing, .nothing])
        // The movement began over something else.
        #expect(answers(Array(moves(CGSize(width: 0, height: 200)).dropFirst())).allSatisfy { $0 == .nothing })
    }

    // MARK: Wheel

    private func wheel(_ y: CGFloat, at time: TimeInterval, isPrecise: Bool = false, x: CGFloat = 0) -> FingerMove {
        FingerMove(phase: .wheel, deltaX: -x, deltaY: -y, isInverted: false, isPrecise: isPrecise, time: time)
    }

    @Test func aWheelOpensAfterAClearMovementDown() {
        #expect(answers([wheel(0.1, at: 0), wheel(1, at: 0.2), wheel(3, at: 0.4)]) == [.nothing, .nothing, .open])
        #expect(answers([wheel(9, at: 0)]) == [.nothing], "one step is an accident, however fast")
    }

    @Test func aWheelThatHesitatesOrTurnsBackDoesNot() {
        #expect(answers((0..<6).map { wheel(1, at: Double($0)) }).allSatisfy { $0 == .nothing })
        let toAndFro = (0..<12).map { wheel($0 % 3 == 2 ? -1 : 1, at: Double($0) / 10) }
        #expect(answers(toAndFro).allSatisfy { $0 == .nothing })
        #expect(answers((0..<6).map { wheel(1, at: Double($0) / 10, x: 5) }).allSatisfy { $0 == .nothing })
    }

    @Test func aWheelWithoutStepsCountsItsPoints() {
        #expect(answers((0..<10).map { wheel(4, at: Double($0) / 60, isPrecise: true) }).allSatisfy { $0 == .nothing })
        #expect(answers((0..<10).map { wheel(12, at: Double($0) / 60, isPrecise: true) }).contains(.open))
    }
}

@Suite("Two fingers over a notice")
struct NoticeSwipeTests {
    private let ground = PanelSwipe.Ground(hasPrevious: false, hasNext: false, canOpen: true)

    @Test func downOpensAndUpSendsItAway() {
        var down = PanelSwipe(ground: ground), up = down
        for step in 1...20 {
            _ = down.move(x: 0, y: 4, at: Double(step) / 60)
            _ = up.move(x: 0, y: -4, at: Double(step) / 60)
        }
        #expect(down.goal == .open)
        #expect(up.goal == .close)
    }
}

@Suite("Where the notch can be pulled")
struct PullAreasTests {
    private let builtIn = PullAreas.Screen(id: 1, notch: NotchGeometry(
        size: CGSize(width: 185.5, height: 32), centerX: 756, topY: 982, isPhysical: true
    ))
    private let external = PullAreas.Screen(id: 2, notch: NotchGeometry(
        size: CGSize(width: 190, height: 24), centerX: 2_472, topY: 1_080, isPhysical: false
    ))

    @Test func onlyTheHousingTakesTheEvents() throws {
        let areas = PullAreas(screens: [builtIn, external], shown: 1, width: 317, followsPointer: false)
        let housing = try #require(areas.housing)
        // Rounded inwards, and as narrow as the hardware even while the notch shows more: there are menus beside it.
        #expect(housing == CGRect(x: 664, y: 950, width: 184, height: 32))
        #expect(areas.pills.isEmpty, "the panel would open on the other screen")
    }

    @Test func theScreenWithThePointerCounts() {
        let areas = PullAreas(screens: [builtIn, external], shown: 2, width: 190, followsPointer: true)
        #expect(areas.housing != nil)
        #expect(areas.isOverPill(CGPoint(x: 2_472, y: 1_080)), "the topmost row")
        #expect(areas.isOverPill(CGPoint(x: 2_380, y: 1_060)))
        #expect(!areas.isOverPill(CGPoint(x: 2_300, y: 1_060)), "beside it are the menus")
        #expect(!areas.isOverPill(CGPoint(x: 2_472, y: 1_050)), "below the menu bar")
        #expect(!areas.isOverPill(CGPoint(x: 756, y: 970)), "the housing has its own area")
    }

    @Test func withoutAHousingWhatIsShownCanBePulled() {
        let areas = PullAreas(screens: [external], shown: 2, width: 310, followsPointer: false)
        #expect(areas.housing == nil)
        #expect(areas.isOverPill(CGPoint(x: 2_330, y: 1_070)), "the ear of an activity")
        #expect(PullAreas(screens: [external], shown: nil, width: 310, followsPointer: false) == PullAreas())
    }

    @Test(arguments: [(24, true), (25, true), (-2_147_483_603, true), (0, false), (3, false), (1_000, false)])
    func anAppInFullScreenKeepsItsFingers(level: Int, isFree: Bool) {
        #expect(PullAreas.isFree(level: level, menuBar: 24...25) == isFree)
    }
}

@Suite("Shape of the pulled notch")
struct PulledShapeTests {
    private let notch = CGSize(width: 185, height: 32)

    @Test func theBottomIsWhereTheFingersAre() {
        for isPhysical in [true, false] {
            let closed = NotchMetrics(phase: .disguised, notch: notch, isPhysical: isPhysical)
            #expect(closed.dropped(by: 0) == closed)
            #expect(closed.dropped(by: 40).height == closed.height + 40)
        }
    }

    /// The spring that finishes the movement always goes on in the same direction.
    @Test func itNeverGetsLargerThanTheSmallestPanel() {
        let closed = NotchMetrics(phase: .disguised, notch: notch, isPhysical: true)
        let open = NotchMetrics(phase: .expanded(.home), notch: notch, isPhysical: true)
        var last = closed
        for distance in stride(from: CGFloat(10), through: PanelSwipe.reach, by: 10) {
            let now = closed.dropped(by: distance)
            #expect(now.width > last.width && now.width < open.width)
            #expect(now.height > last.height && now.height < open.height)
            #expect(now.topRadius <= open.topRadius && now.bottomRadius <= open.bottomRadius)
            last = now
        }
    }

    @Test func theHintIsACoupleOfPoints() {
        let closed = NotchMetrics(phase: .disguised, notch: notch, isPhysical: true)
        #expect(closed.swollen.height - closed.height == 3)
        #expect(closed.swollen.bodyWidth <= notch.width, "what sticks out is only the curve towards the edge of the screen")
    }
}
