import CoreGraphics
import Foundation
import NocthlyCore
import NocthlyDesign

/// Where everything in the grid is: rows of one height filled from side to side, in the order things were copied.
///
/// The places are worked out here and not by a stack, so that only what is on screen has to exist and what changes place
/// can travel to the new one.
nonisolated struct ClipPlan: Sendable {
    enum Group: Hashable, Sendable {
        case pinned
        /// Midnight.
        case day(Date)
    }

    struct Heading: Identifiable, Sendable {
        var id: Group
        var frame: CGRect
    }

    struct Tile: Identifiable, Sendable {
        var clip: Clip
        var face: ClipFace
        var frame: CGRect
        var row: Int
        var id: UUID { clip.id }
    }

    enum Direction: Sendable { case left, right, up, down }

    static let width = NotchLayout.panelWidth - NTheme.Space.inset * 2
    static let rowHeight: CGFloat = 96
    static let spacing: CGFloat = 6
    static let headingHeight: CGFloat = 18

    private(set) var headings: [Heading] = []
    private(set) var tiles: [Tile] = []
    private(set) var height: CGFloat = 0
    /// The tiles of each row.
    private var rows: [Range<Int>] = []
    private var places: [UUID: Int] = [:]

    init() {}

    /// - Parameter clips: pinned first, then newest first, as the repository gives them.
    init(_ clips: [Clip], faces: [UUID: ClipFace], calendar: Calendar) {
        for (group, clips) in Self.groups(of: clips, calendar: calendar) {
            let top = headings.isEmpty ? NTheme.Space.xs : height + NTheme.Space.m - Self.spacing
            headings.append(Heading(id: group, frame: CGRect(x: 0, y: top, width: Self.width, height: Self.headingHeight)))
            height = top + Self.headingHeight + Self.spacing
            let members = clips.map { ($0, faces[$0.id] ?? ClipFace($0)) }
            for row in Self.rows(of: members.map(\.1)) {
                var x: CGFloat = 0
                let start = tiles.count
                for ((clip, face), width) in zip(members[row.items], row.widths) {
                    places[clip.id] = tiles.count
                    tiles.append(Tile(
                        clip: clip, face: face, frame: CGRect(x: x, y: height, width: width, height: Self.rowHeight), row: rows.count
                    ))
                    x += width + Self.spacing
                }
                rows.append(start..<tiles.count)
                height += Self.rowHeight + Self.spacing
            }
        }
        if !tiles.isEmpty { height -= Self.spacing }
    }

    var isEmpty: Bool { tiles.isEmpty }

    subscript(id: UUID?) -> Tile? { id.flatMap { places[$0] }.map { tiles[$0] } }

    func contains(_ id: UUID?) -> Bool { id.map { places[$0] != nil } ?? false }

    private static func groups(of clips: [Clip], calendar: Calendar) -> [(Group, [Clip])] {
        var groups: [(Group, [Clip])] = []
        var day: DateInterval?
        for clip in clips {
            let group: Group
            if clip.isPinned {
                group = .pinned
            } else {
                // They come newest first, so a day is worked out once for all that was copied in it.
                if day.map({ clip.copiedAt >= $0.start && clip.copiedAt < $0.end }) != true { day = calendar.dateInterval(of: .day, for: clip.copiedAt) }
                group = .day(day?.start ?? clip.copiedAt)
            }
            if groups.last?.0 == group { groups[groups.count - 1].1.append(clip) } else { groups.append((group, [clip])) }
        }
        return groups
    }

    // MARK: What is on screen

    /// The tiles between two heights. They are in rows from top to bottom, so nothing has to be searched one by one.
    func tiles(from top: CGFloat, to bottom: CGFloat) -> ArraySlice<Tile> {
        let first = rows.partitioningIndex { tiles[$0.lowerBound].frame.maxY >= top }
        let end = rows.partitioningIndex { tiles[$0.lowerBound].frame.minY > bottom }
        guard first < end else { return [] }
        return tiles[rows[first].lowerBound..<rows[end - 1].upperBound]
    }

    func headings(from top: CGFloat, to bottom: CGFloat) -> [Heading] { headings.filter { $0.frame.maxY >= top && $0.frame.minY <= bottom } }

    // MARK: Moving about

    /// Left and right follow the order of the tiles; up and down go to the one that is closest to the middle of this one.
    func next(from id: UUID?, _ direction: Direction) -> UUID? {
        guard let id, let index = places[id] else { return tiles.first?.id }
        let tile = tiles[index]
        switch direction {
        case .left: return index > 0 ? tiles[index - 1].id : nil
        case .right: return index + 1 < tiles.count ? tiles[index + 1].id : nil
        case .up: return tile.row > 0 ? closest(to: tile.frame.midX, in: rows[tile.row - 1]) : nil
        case .down: return tile.row + 1 < rows.count ? closest(to: tile.frame.midX, in: rows[tile.row + 1]) : nil
        }
    }

    /// Who gets the selection when this one goes away.
    func neighbour(of id: UUID) -> UUID? { next(from: id, .right) ?? next(from: id, .left) }

    private func closest(to x: CGFloat, in row: Range<Int>) -> UUID? {
        row.min { abs(tiles[$0].frame.midX - x) < abs(tiles[$1].frame.midX - x) }.map { tiles[$0].id }
    }

    // MARK: Rows

    struct Row: Equatable, Sendable {
        var items: Range<Int>
        var widths: [CGFloat]
    }

    /// Breaks the faces into rows that go from side to side. The last one stays as it is, unless it almost gets there.
    static func rows(of faces: [ClipFace], width: CGFloat = width, spacing: CGFloat = spacing) -> [Row] {
        var rows: [Row] = [], start = 0
        while start < faces.count {
            var end = start, taken: CGFloat = 0
            while end < faces.count {
                let more = faces[end].width + (end > start ? spacing : 0)
                if taken + more > width { break }
                taken += more
                end += 1
            }
            if end == faces.count, taken < width * 0.84 {
                rows.append(Row(items: start..<end, widths: faces[start..<end].map(\.width)))
                return rows
            }
            // One wider than a row still has to be somewhere.
            if end == start { end += 1 }
            var fitted = fit(faces[start..<end], into: width - spacing * CGFloat(end - start - 1))
            // One more, squeezed, may leave everyone closer to the width they want.
            if end < faces.count, let tight = fit(faces[start...end], into: width - spacing * CGFloat(end - start)),
               fitted.map({ strain(tight, faces[start...end]) < strain($0, faces[start..<end]) }) ?? true {
                fitted = tight
                end += 1
            }
            rows.append(Row(items: start..<end, widths: fitted ?? [width]))
            start = end
        }
        return rows
    }

    /// Widths that add up to `width`. `nil` when somebody would have to be narrower than it can be.
    private static func fit(_ faces: ArraySlice<ClipFace>, into width: CGFloat) -> [CGFloat]? {
        guard faces.reduce(0, { $0 + $1.minimum }) <= width else { return nil }
        var widths = faces.map(\.width)
        var free = Array(widths.indices)
        // Whoever reaches the minimum stays there, and the others share what is still too much.
        while !free.isEmpty {
            let slack = width - widths.reduce(0, +)
            guard abs(slack) > 0.01 else { break }
            let total = free.reduce(0) { $0 + faces[faces.startIndex + $1].give * widths[$1] }
            guard total > 0 else { break }
            var stuck: Set<Int> = []
            for index in free {
                let face = faces[faces.startIndex + index]
                widths[index] += slack * face.give * widths[index] / total
                if widths[index] < face.minimum {
                    widths[index] = face.minimum
                    stuck.insert(index)
                }
            }
            if stuck.isEmpty { break }
            free.removeAll(where: stuck.contains)
        }
        return widths
    }

    /// How far from what they want, for the worst of them.
    private static func strain(_ widths: [CGFloat], _ faces: ArraySlice<ClipFace>) -> CGFloat {
        zip(widths, faces).map { abs(log($0 / $1.width)) }.max() ?? 0
    }
}

private nonisolated extension Array {
    /// The first index whose element meets a condition that, once true, stays true.
    func partitioningIndex(where isBeyond: (Element) -> Bool) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if isBeyond(self[middle]) { high = middle } else { low = middle + 1 }
        }
        return low
    }
}
