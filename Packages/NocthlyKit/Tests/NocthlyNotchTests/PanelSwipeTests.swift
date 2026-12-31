import CoreGraphics
import Foundation
import Testing
@testable import NocthlyNotch

@Suite("Two fingers")
struct PanelSwipeTests {
    /// Moves in small steps, as a trackpad reports it, 1/60 s apart.
    private func swipe(
        _ total: CGSize, steps: Int = 20, on ground: PanelSwipe.Ground = .init()
    ) -> (swipe: PanelSwipe, answers: [PanelSwipe.Answer]) {
        var swipe = PanelSwipe(ground: ground)
        let answers = (1...steps).map { step in
            swipe.move(x: total.width / CGFloat(steps), y: total.height / CGFloat(steps), at: Double(step) / 60)
        }
        return (swipe, answers)
    }

    @Test func sidewaysGoesToTheNeighbours() {
        #expect(swipe(CGSize(width: -120, height: 8)).swipe.goal == .next)
        #expect(swipe(CGSize(width: 120, height: -8)).swipe.goal == .previous)
    }

    @Test func theContentFollowsTheFingers() throws {
        guard case .slide(let near)? = swipe(CGSize(width: 40, height: 0)).answers.last,
              case .slide(let far)? = swipe(CGSize(width: 160, height: 0)).answers.last else { throw Failure() }
        #expect(near > 30 && near <= 40)
        #expect(far > near && far < 160)
    }

    @Test func aShortSlowMovementChangesNothing() {
        #expect(swipe(CGSize(width: 50, height: 0), steps: 60).swipe.goal == nil)
    }

    @Test func aFlickIsEnough() {
        #expect(swipe(CGSize(width: -50, height: 0), steps: 4).swipe.goal == .next)
        #expect(swipe(CGSize(width: 0, height: -40), steps: 4).swipe.goal == .close)
    }

    /// The person changed their mind on the way.
    @Test func comingBackCancels() {
        var (swipe, _) = swipe(CGSize(width: -120, height: 0))
        #expect(swipe.goal == .next)
        for step in 1...20 { _ = swipe.move(x: 4.5, y: 0, at: 1 + Double(step) / 60) }
        #expect(swipe.goal == nil)
    }

    @Test func thereIsAWallWhereThereIsNoScreen() throws {
        let (swipe, answers) = swipe(CGSize(width: 300, height: 0), on: .init(hasPrevious: false))
        #expect(swipe.goal == nil)
        guard case .slide(let offset)? = answers.last else { throw Failure() }
        #expect(offset > 0 && offset <= PanelSwipe.wall)
    }

    @Test func upClosesOnlyWhereNothingScrolls() {
        #expect(swipe(CGSize(width: 3, height: -80)).swipe.goal == .close)
        let list = swipe(CGSize(width: 3, height: -80), on: .init(scrollsVertically: true))
        #expect(list.swipe.goal == nil)
        #expect(list.answers.last == .leave)
        #expect(swipe(CGSize(width: 0, height: -80), on: .init(canClose: false)).answers.last == .leave)
        #expect(swipe(CGSize(width: 0, height: 80)).answers.last == .leave)
    }

    @Test func aRowThatScrollsKeepsTheFingers() {
        let row = swipe(CGSize(width: 120, height: 0), on: .init(scrollsSideways: true))
        #expect(row.answers.last == .leave)
        #expect(row.swipe.goal == nil)
        // A list that only goes up and down still lets the screens change.
        #expect(swipe(CGSize(width: 120, height: 0), on: .init(scrollsVertically: true)).swipe.goal == .previous)
    }

    @Test func waitsUntilTheDirectionIsClear() {
        var swipe = PanelSwipe(ground: .init())
        #expect(swipe.move(x: 2, y: 1, at: 0) == .wait)
        #expect(swipe.goal == nil)
        #expect(swipe.move(x: 1, y: 0, at: 0.01) == .wait)
    }

    @Test func fingersComingTogetherClose() {
        var pinch = PanelPinch()
        #expect(pinch.move(by: 0.3) == 0, "apart is nothing")
        #expect(!pinch.closes)
        pinch = PanelPinch()
        let lift = pinch.move(by: -0.1)
        #expect(lift > 0)
        #expect(!pinch.closes)
        #expect(pinch.move(by: -0.15) > lift)
        #expect(pinch.closes)
    }

    private struct Failure: Error {}
}
