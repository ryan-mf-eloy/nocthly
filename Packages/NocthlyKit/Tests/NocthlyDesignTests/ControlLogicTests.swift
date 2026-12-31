import Foundation
import SwiftUI
import Testing
@testable import NocthlyDesign

struct SelectionMathTests {
    @Test func skipsDisabledOptions() {
        let enabled = [true, false, true]
        #expect(SelectionMath.next(from: 0, by: 1, enabled: enabled, wraps: false) == 2)
        #expect(SelectionMath.next(from: 2, by: -1, enabled: enabled, wraps: false) == 0)
    }

    @Test func stopsOrWrapsAtTheEnds() {
        let enabled = [true, true, false]
        #expect(SelectionMath.next(from: 1, by: 1, enabled: enabled, wraps: false) == nil)
        #expect(SelectionMath.next(from: 1, by: 1, enabled: enabled, wraps: true) == 0)
        #expect(SelectionMath.next(from: 0, by: -1, enabled: enabled, wraps: true) == 1)
    }

    @Test func startsFromTheNearestEnd() {
        #expect(SelectionMath.next(from: nil, by: 1, enabled: [true, true], wraps: false) == 0)
        #expect(SelectionMath.next(from: nil, by: -1, enabled: [true, true], wraps: false) == 1)
        #expect(SelectionMath.next(from: nil, by: 1, enabled: [], wraps: true) == nil)
        #expect(SelectionMath.next(from: 0, by: 1, enabled: [false, false], wraps: true) == nil)
    }
}

struct SliderMathTests {
    @Test func snapsAndClamps() {
        #expect(SliderMath.value(at: 0.52, in: 0...10, step: 1) == 5)
        #expect(SliderMath.value(at: 2, in: 0...10, step: nil) == 10)
        #expect(SliderMath.value(at: -1, in: 5...10, step: nil) == 5)
        #expect(SliderMath.value(at: 1, in: 0...10, step: 4) == 8)
        #expect(abs(SliderMath.value(at: 1, in: 0...0.3, step: 0.1) - 0.3) < 0.0001)
    }

    @Test func convertsBack() {
        #expect(SliderMath.fraction(of: 7.5, in: 5...10) == 0.5)
        #expect(SliderMath.fraction(of: 1, in: 1...1) == 0)
        #expect(SliderMath.fraction(of: 99, in: 0...10) == 1)
    }

    @Test func arrowKeysMoveOneStep() {
        #expect(SliderMath.nudged(5, by: 1, in: 0...10, step: 2) == 7)
        #expect(SliderMath.nudged(0.5, by: -1, in: 0...1, step: nil) == 0.45)
        #expect(SliderMath.nudged(10, by: 1, in: 0...10, step: 2) == 10)
        #expect(SliderMath.nudged(8, by: 1, in: 0...10, step: 4) == 8)
    }
}

struct TextAreaMathTests {
    @Test func growsBetweenItsLimits() {
        #expect(TextAreaMath.height(content: 10, line: 16, lines: 1...4) == 16)
        #expect(TextAreaMath.height(content: 40.2, line: 16, lines: 1...4) == 41)
        #expect(TextAreaMath.height(content: 500, line: 16, lines: 1...4) == 64)
        #expect(TextAreaMath.height(content: 0, line: 16, lines: 3...4) == 48)
    }
}

struct ScrollMetricsTests {
    @Test func fadesOnlyWhereThereIsMore() {
        let top = ScrollMetrics(offset: 0, content: 300, container: 100)
        #expect(top.startFade(length: 20) == 0)
        #expect(top.endFade(length: 20) == 1)
        let middle = ScrollMetrics(offset: 10, content: 300, container: 100)
        #expect(middle.startFade(length: 20) == 0.5)
        let bottom = ScrollMetrics(offset: 200, content: 300, container: 100)
        #expect(bottom.startFade(length: 20) == 1)
        #expect(bottom.endFade(length: 20) == 0)
        let short = ScrollMetrics(offset: 0, content: 80, container: 100)
        #expect(short.startFade(length: 20) == 0 && short.endFade(length: 20) == 0)
        #expect(short.thumb == nil)
        #expect(top.startFade(length: 0) == 0 && top.endFade(length: 0) == 0)
    }

    @Test func thumbStaysInside() throws {
        let start = try #require(ScrollMetrics(offset: -40, content: 1000, container: 100).thumb)
        #expect(start.position == 0)
        #expect(start.length == 24)
        let end = try #require(ScrollMetrics(offset: 5000, content: 1000, container: 100).thumb)
        #expect(end.position == 76)
        let half = try #require(ScrollMetrics(offset: 50, content: 200, container: 100).thumb)
        #expect(half.position == 25 && half.length == 50)
    }
}

struct PanelPlacementTests {
    let container = CGSize(width: 400, height: 300)
    let menu = CGSize(width: 160, height: 100)

    @Test func opensBelowWhenItFits() {
        let anchor = CGRect(x: 40, y: 20, width: 80, height: 30)
        let origin = PanelPlacement.origin(anchor: anchor, size: menu, container: container, attachment: .leading)
        #expect(origin == CGPoint(x: 40, y: 56))
        let trailing = PanelPlacement.origin(
            anchor: CGRect(x: 280, y: 20, width: 80, height: 30), size: menu, container: container, attachment: .trailing
        )
        #expect(trailing.x == 200)
    }

    @Test func opensAboveNearTheBottom() {
        let anchor = CGRect(x: 40, y: 250, width: 80, height: 30)
        let origin = PanelPlacement.origin(anchor: anchor, size: menu, container: container, attachment: .leading)
        #expect(origin.y == 144)
    }

    /// The camera housing would cover its first line.
    @Test func whatOpensUpwardsStaysUnderTheHeader() {
        let anchor = CGRect(x: 150, y: 210, width: 80, height: 60)
        let height = PanelPlacement.maximumHeight(anchor: anchor, container: container)
        let origin = PanelPlacement.origin(anchor: anchor, size: CGSize(width: 160, height: height), container: container, attachment: .leading)
        #expect(origin.y == PanelPlacement.top)
    }

    @Test func whatNeedsAllItsHeightGoesOverItsButton() {
        let anchor = CGRect(x: 150, y: 150, width: 80, height: 20)
        let room = PanelPlacement.maximumHeight(anchor: anchor, container: container, coversAnchor: true)
        #expect(room == 252)
        func top(_ height: CGFloat) -> CGFloat {
            PanelPlacement.origin(
                anchor: anchor, size: CGSize(width: 160, height: height), container: container, attachment: .leading, coversAnchor: true
            ).y
        }
        #expect(top(room) == PanelPlacement.top)
        #expect(top(200) == 92)
        // Beside it when there is room.
        #expect(top(100) == 176)
    }

    @Test func neverLeavesThePanel() {
        for attachment in [PanelAttachment.leading, .center, .trailing] {
            for x in stride(from: CGFloat(0), through: 380, by: 20) {
                for y in stride(from: CGFloat(0), through: 280, by: 20) {
                    let anchor = CGRect(x: x, y: y, width: 20, height: 20)
                    let height = min(menu.height, PanelPlacement.maximumHeight(anchor: anchor, container: container))
                    let size = CGSize(width: menu.width, height: height)
                    let origin = PanelPlacement.origin(anchor: anchor, size: size, container: container, attachment: attachment)
                    let frame = CGRect(origin: origin, size: size)
                    #expect(CGRect(origin: .zero, size: container).contains(frame))
                    #expect(!frame.intersects(anchor))
                }
            }
        }
    }
}

struct ShortcutHintTests {
    @Test(arguments: [
        ("⌃⌥N", ["⌃", "⌥", "N"]), ("⌘ Return", ["⌘", "Return"]), ("Esc", ["Esc"]), ("⇧⌘F5", ["⇧", "⌘", "F5"]), ("", []),
    ])
    func splitsIntoKeys(_ shortcut: String, _ keys: [String]) {
        #expect(NShortcutHint.split(shortcut) == keys)
    }
}

struct WaveformTests {
    @Test func levelsOfDifferentLengthsAdd() {
        let one = AnimatableLevels(values: [1, 2])
        let two = AnimatableLevels(values: [1, 1, 1])
        #expect((one + two).values == [2, 3, 1])
        #expect((one - two).values == [0, 1, -1])
        #expect((AnimatableLevels.zero + one) == one)
        var scaled = one
        scaled.scale(by: 0.5)
        #expect(scaled.values == [0.5, 1])
        #expect(one.magnitudeSquared == 5)
    }

    @Test func oneLevelBecomesAGroupOfBars() {
        let bars = Waveform.spread(1, over: 5)
        #expect(bars.count == 5)
        #expect(bars.max() == bars[2])
        #expect(Waveform.spread(0, over: 5).allSatisfy { $0 == 0 })
        #expect(Waveform.spread(0.4, over: 1) == [0.4])
        #expect(Waveform.spread(0.4, over: 0).isEmpty)
    }
}

struct ServiceStyleTests {
    @MainActor @Test func everyMarkCanBeDrawn() throws {
        for key in BrandArt.sources.keys {
            let art = try #require(BrandArt.named(key), "\(key)")
            #expect(!art.layers.isEmpty, "\(key)")
        }
    }

    @Test func aServiceIsRecognisedByItsIdOrByTheWordsOfItsName() {
        #expect(ServiceStyle.resolve(id: "slack", name: "Slack").glyph == .brand("slack"))
        #expect(ServiceStyle.resolve(id: "claudeCLI", name: "Claude Code").glyph == .brand("claude"))
        #expect(ServiceStyle.resolve(id: nil, name: "Figma (dev)").glyph == .brand("figma"))
        #expect(ServiceStyle.resolve(id: "mcp.linear.app", name: "Trabalho").glyph == .brand("linear"))
        #expect(ServiceStyle.resolve(id: nil, name: "Google Calendar").glyph == .brand("google-calendar"))
        #expect(ServiceStyle.brand(in: "Meu servidor MCP") == nil)
    }

    @Test func unknownServicesGetAStableInitialAndColor() {
        let style = ServiceStyle.resolve(id: nil, name: "  acme tools")
        #expect(style.glyph == .monogram("A"))
        #expect(style == ServiceStyle.resolve(id: "something-new", name: "  acme tools"))
        #expect(ServiceStyle.color(for: "Acme") == ServiceStyle.color(for: "ACME"))
        #expect(ServiceStyle.resolve(id: nil, name: "").glyph == .monogram("?"))
    }

    @Test func coloursReadOnBlack() throws {
        for hex in Array(ServiceStyle.tints.values) + ServiceStyle.palette {
            let color = try #require(NColorValue(hex: hex))
            #expect(color.readable().contrast(on: NColorValue(white: 0)) >= 4.5, "\(hex)")
        }
    }

    @Test func peopleSeenTogetherHaveDifferentColours() {
        // The two share a colour by name alone.
        #expect(ServiceStyle.color(for: "Marina") == ServiceStyle.color(for: "Theo"))
        let two = PeopleColors(["Marina", "Theo"])
        #expect(two["Marina"] == ServiceStyle.color(for: "Marina"))
        #expect(two["theo"] != two["Marina"])

        let everybody = ["Marina", "Theo", "Priya", "Jonas", "Ana", "Leo", "Kim", "Sam"]
        #expect(Set(everybody.compactMap { PeopleColors(everybody)[$0] }).count == ServiceStyle.palette.count)
        // Whoever arrives later changes nobody's colour, even with more people than colours.
        let more = PeopleColors(everybody + ["Rui"])
        #expect(everybody.allSatisfy { more[$0] == PeopleColors(everybody)[$0] })
        #expect(more["Rui"] == ServiceStyle.color(for: "Rui"))
    }
}

struct StepSliderTests {
    @Test func theNearestStopWins() {
        let stops = [0, 100, 200, 300].map { StepMath.step(at: CGFloat($0) + StepMath.knob / 2, count: 4, travel: 300) }
        #expect(stops == [0, 1, 2, 3])
        #expect(StepMath.step(at: 160 + StepMath.knob / 2, count: 4, travel: 300) == 2)
        #expect(StepMath.step(at: -40, count: 4, travel: 300) == 0)
        #expect(StepMath.step(at: 900, count: 4, travel: 300) == 3)
        #expect(StepMath.step(at: 10, count: 1, travel: 300) == 0)
    }

    @Test func theKnobStopsUnderItsLabel() {
        #expect((0..<4).map { StepMath.position(of: $0, count: 4, travel: 300) } == [0, 100, 200, 300])
        #expect(StepMath.position(of: 0, count: 1, travel: 300) == 0)
    }
}

@MainActor
struct PageWayTests {
    @Test func deeperPagesComeFromTheRightAndBackFromTheLeft() {
        let way = PageWay()
        way.go(to: 0)
        #expect(way.direction == 0)
        way.go(to: 1)
        #expect(way.direction == 1)
        way.go(to: 1)
        #expect(way.direction == 1)
        way.go(to: 0)
        #expect(way.direction == -1)
    }
}

struct AvatarTests {
    @Test(arguments: [
        ("Marina Alves Costa", "MC"), ("Theo", "T"), ("ana@example.com", "A"), ("theo.brandao@example.com", "TB"), ("", "?"), ("@", "?"),
    ])
    func initialsAreOfTheNameAndNotOfTheAddress(_ name: String, _ initials: String) {
        #expect(NAvatar.initials(of: name) == initials)
    }

    /// In Geist Semibold two capitals take up to 1.6 times their size, but for a few pairs with an M or a W.
    @Test(arguments: [16, 18, 20, 22, 32] as [CGFloat])
    func aNeighbourNeverHidesPartOfTheInitials(_ side: CGFloat) {
        let beforeInitials = (side - 1.6 * 0.4 * side) / 2
        #expect(AvatarRow.overlap(side) > 0, "they still touch")
        #expect(AvatarRow.overlap(side) + AvatarRow.gap < beforeInitials)
    }

    @Test func asManyPeopleAsFitAreDrawn() {
        #expect(AvatarRow.shown(of: 3, side: 20, in: 200) == 3)
        #expect(AvatarRow.shown(of: 5, side: 20, in: 200) == 3, "never a long row")
        #expect(AvatarRow.shown(of: 4, side: 20, in: 60) == 2)
        #expect(AvatarRow.shown(of: 1, side: 20, in: 20) == 1)
        #expect(AvatarRow.shown(of: 2, side: 20, in: 10) == 0)
        for room in stride(from: 20 as CGFloat, through: 120, by: 5) {
            let shown = AvatarRow.shown(of: 4, side: 20, in: room)
            #expect(AvatarRow.width(of: shown, side: 20) <= room || shown == 0)
        }
    }
}
