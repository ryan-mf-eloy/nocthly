import CoreGraphics
import Foundation
import NocthlyCore
import Testing
@testable import ClipboardFeature

struct ClipPlanTests {
    private func plan(_ clips: [Clip]) -> ClipPlan { ClipPlan(clips, faces: [:], calendar: utc) }

    private var mixed: [Clip] {
        (0..<60).map { index in
            let minutes = Double(index)
            return switch index % 5 {
            case 0: clip("https://example.com/\(index)", .link, title: "A page with a name \(index)", minutes: minutes)
            case 1: clip("#8B7CFF", .color, minutes: minutes)
            case 2: Clip(kind: .image, copiedAt: noon.addingTimeInterval(-minutes * 60), pixelWidth: 1_600, pixelHeight: 900 + index * 20)
            case 3: clip("/a/one.pdf\n/a/two.pdf", .files, minutes: minutes)
            default: clip(String(repeating: "words that go on ", count: index % 7 + 1), minutes: minutes, isFormatted: index.isMultiple(of: 2))
            }
        }
    }

    @Test func rowsGoFromSideToSideWithoutOverlaps() {
        let plan = plan(mixed)
        #expect(plan.tiles.count == 60)
        let rows = Dictionary(grouping: plan.tiles, by: \.row)
        for (index, row) in rows {
            #expect(row.first?.frame.minX == 0)
            for (one, next) in zip(row, row.dropFirst()) { #expect(abs(next.frame.minX - one.frame.maxX - ClipPlan.spacing) < 0.01) }
            #expect((row.last?.frame.maxX ?? 0) <= ClipPlan.width + 0.01)
            // Only the last one may stop halfway.
            if index != rows.count - 1 { #expect(abs((row.last?.frame.maxX ?? 0) - ClipPlan.width) < 0.01) }
        }
    }

    @Test func nobodyGetsTooNarrowForItsButtons() {
        for tile in plan(mixed).tiles { #expect(tile.frame.width >= tile.face.minimum - 0.01) }
    }

    @Test func theOrderIsTheOrderOfCopying() {
        let clips = mixed
        #expect(plan(clips).tiles.map(\.id) == clips.map(\.id))
    }

    @Test func pinnedComeFirstAndThenTheDays() {
        let plan = plan([
            clip("pinned", minutes: 9_000, isPinned: true), clip("now"), clip("earlier", minutes: 60), clip("yesterday", minutes: 1_440), clip("long ago", minutes: 90_000),
        ])
        #expect(plan.headings.count == 4)
        #expect(plan.headings.first?.id == .pinned)
        #expect(plan.headings.dropFirst().first?.id == .day(utc.startOfDay(for: noon)))
        // Each heading is above its own tiles, and below the ones before.
        #expect(plan.headings.map(\.frame.minY) == plan.headings.map(\.frame.minY).sorted())
        #expect(plan.tiles[1].frame.minY == plan.tiles[2].frame.minY)
        #expect(plan.tiles[3].frame.minY > plan.headings[2].frame.minY)
        #expect(plan.height == plan.tiles.last?.frame.maxY)
    }

    @Test func aFewStayTheSizeTheyWant() {
        let plan = plan([clip("#8B7CFF", .color), clip("482 913")])
        #expect(plan.tiles.map(\.frame.width) == plan.tiles.map(\.face.width))
    }

    @Test func onlyWhatIsNearTheScreenIsGiven() {
        let plan = plan((0..<3_000).map { clip("Some words to fill a tile, number \($0)", minutes: Double($0)) })
        let some = plan.tiles(from: 2_000, to: 2_600)
        #expect(!some.isEmpty)
        #expect(some.count < 60)
        for tile in plan.tiles where tile.frame.maxY >= 2_000 && tile.frame.minY <= 2_600 { #expect(some.contains { $0.id == tile.id }) }
        #expect(plan.tiles(from: plan.height + 500, to: plan.height + 900).isEmpty)
        #expect(ClipPlan().tiles(from: 0, to: 900).isEmpty)
    }

    @Test func arrowsFollowWhatIsSeen() throws {
        let plan = plan(mixed)
        let first = try #require(plan.tiles.first)
        #expect(plan.next(from: nil, .down) == first.id)
        #expect(plan.next(from: first.id, .left) == nil)
        #expect(plan.next(from: first.id, .up) == nil)
        #expect(plan.next(from: first.id, .right) == plan.tiles[1].id)
        // Right at the end of a row goes to the next one.
        let end = try #require(plan.tiles.last { $0.row == 0 })
        #expect(plan[plan.next(from: end.id, .right)]?.row == 1)
        // Down lands on something that is below, not beside.
        let below = try #require(plan[plan.next(from: end.id, .down)])
        #expect(below.row == 1)
        #expect(below.frame.maxX > end.frame.minX)
        #expect(plan.next(from: plan.tiles.last?.id, .down) == nil)
    }

    @Test func whoGetsTheSelectionOfOneThatLeaves() {
        let clips = [clip("a"), clip("b", minutes: 1), clip("c", minutes: 2)], plan = plan(clips)
        #expect(plan.neighbour(of: clips[0].id) == clips[1].id)
        #expect(plan.neighbour(of: clips[2].id) == clips[1].id)
        #expect(self.plan([clips[0]]).neighbour(of: clips[0].id) == nil)
    }

    @Test func oneWiderThanARowStillHasAPlace() {
        var face = ClipFace(clip("x"))
        face.width = 900
        face.minimum = 700
        #expect(ClipPlan.rows(of: [face, face], width: 600) == [.init(items: 0..<1, widths: [600]), .init(items: 1..<2, widths: [600])])
    }
}
