import Foundation
import NocthlyCore

/// Part of a small picture, in its pixels.
struct PixelArea: Hashable, Sendable {
    var x: Int
    var y: Int
    var width: Int
    var height: Int

    var size: Int { width * height }

    init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    init(all image: GreyImage) { self.init(x: 0, y: 0, width: image.width, height: image.height) }

    /// The same place, give or take the pixels that scaling moves.
    func isClose(to other: PixelArea, within limit: Int) -> Bool {
        abs(x - other.x) <= limit && abs(y - other.y) <= limit
            && abs(x + width - other.x - other.width) <= limit && abs(y + height - other.y - other.height) <= limit
    }
}

/// Finds the one large area of a meeting window: the place where a shared screen is shown.
///
/// Meeting apps lay out rectangles over one background colour. The window is cut wherever that colour goes from side
/// to side, again and again, until nothing can be cut. A shared screen is then the only large piece, with straight
/// borders; people are several pieces of about the same size.
struct StageFinder {
    /// Parts of the window, 0…1.
    private static let smallest = 0.24, largest = 0.985
    private static let narrowest = 0.34, lowest = 0.3
    /// The next piece can have at most this part of the stage. More means a gallery, or two people side by side.
    private static let rival = 0.5
    /// Grey levels a background may vary, from compression.
    private static let tolerance = 3
    /// A line may have this little of anything else and still be background.
    private static let clean = 0.985

    private let image: GreyImage
    /// How many background pixels there are above and to the left of each point.
    private let sums: [Int32]

    static func find(in image: GreyImage) -> PixelArea? {
        guard image.width >= 60, image.height >= 40 else { return nil }
        return backgrounds(of: image).compactMap { StageFinder(image, background: $0).stage() }.max { $0.size < $1.size }
    }

    /// The commonest colours among flat areas.
    private static func backgrounds(of image: GreyImage) -> [Int] {
        var counts = [Int](repeating: 0, count: 256)
        for y in 0..<(image.height - 1) {
            let row = y * image.width
            for index in row..<(row + image.width - 1) {
                let value = Int(image.pixels[index])
                if abs(value - Int(image.pixels[index + 1])) <= 1, abs(value - Int(image.pixels[index + image.width])) <= 1 { counts[value] += 1 }
            }
        }
        var tones: [Int] = []
        for _ in 0..<4 {
            guard let peak = counts.indices.max(by: { counts[$0] < counts[$1] }), counts[peak] * 200 > image.pixels.count else { break }
            tones.append(peak)
            for tone in max(0, peak - 4)...min(255, peak + 4) { counts[tone] = 0 }
        }
        return tones
    }

    private init(_ image: GreyImage, background: Int) {
        self.image = image
        let stride = image.width + 1
        var sums = [Int32](repeating: 0, count: stride * (image.height + 1))
        for y in 0..<image.height {
            var line: Int32 = 0
            for x in 0..<image.width {
                if abs(Int(image.pixels[y * image.width + x]) - background) <= Self.tolerance { line += 1 }
                sums[(y + 1) * stride + x + 1] = sums[y * stride + x + 1] + line
            }
        }
        self.sums = sums
    }

    /// 0…1, how much of an area is background.
    private func background(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> Double {
        let stride = image.width + 1
        let count = sums[(y + height) * stride + x + width] - sums[y * stride + x + width] - sums[(y + height) * stride + x] + sums[y * stride + x]
        return Double(count) / Double(width * height)
    }

    // MARK: Cutting

    private func stage() -> PixelArea? {
        let window = PixelArea(all: image)
        let pieces = cut(window, depth: 0).sorted { $0.size > $1.size }
        guard let stage = pieces.first else { return nil }
        let part = Double(stage.size) / Double(window.size)
        guard part >= Self.smallest, part <= Self.largest,
              Double(stage.width) >= Self.narrowest * Double(window.width), Double(stage.height) >= Self.lowest * Double(window.height),
              pieces.dropFirst().first.map({ Double($0.size) <= Self.rival * Double(stage.size) }) ?? true,
              hasBorders(stage), isSurrounded(stage)
        else { return nil }
        return stage
    }

    private func cut(_ area: PixelArea, depth: Int) -> [PixelArea] {
        guard let area = trimmed(area), area.size * 50 > image.pixels.count else { return [] }
        guard depth < 8 else { return [area] }
        let bands = pieces(area.height) { background(area.x, area.y + $0, area.width, 1) }
        if bands.count > 1 {
            return bands.flatMap { cut(PixelArea(x: area.x, y: area.y + $0.lowerBound, width: area.width, height: $0.count), depth: depth + 1) }
        }
        let columns = pieces(area.width) { background(area.x + $0, area.y, 1, area.height) }
        if columns.count > 1 {
            return columns.flatMap { cut(PixelArea(x: area.x + $0.lowerBound, y: area.y, width: $0.count, height: area.height), depth: depth + 1) }
        }
        return [area]
    }

    /// What stays between the lines that are background. A single line may be a border inside a slide.
    private func pieces(_ length: Int, background: (Int) -> Double) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var start = 0, gap = 0
        for line in 0..<length {
            if background(line) >= Self.clean {
                gap += 1
                continue
            }
            if gap >= 2 {
                if line - gap > start { result.append(start..<(line - gap)) }
                start = line
            }
            gap = 0
        }
        if length - gap > start { result.append(start..<(length - gap)) }
        return result
    }

    private func trimmed(_ area: PixelArea) -> PixelArea? {
        var (left, top, right, bottom) = (area.x, area.y, area.x + area.width, area.y + area.height)
        while top < bottom, background(left, top, right - left, 1) >= Self.clean { top += 1 }
        while bottom > top, background(left, bottom - 1, right - left, 1) >= Self.clean { bottom -= 1 }
        guard top < bottom else { return nil }
        while left < right, background(left, top, 1, bottom - top) >= Self.clean { left += 1 }
        while right > left, background(right - 1, top, 1, bottom - top) >= Self.clean { right -= 1 }
        return left < right ? PixelArea(x: left, y: top, width: right - left, height: bottom - top) : nil
    }

    /// The background is above and below it, or on both sides. The page under the bars of a browser has it only above.
    private func isSurrounded(_ area: PixelArea) -> Bool {
        let right = area.x + area.width, bottom = area.y + area.height
        func isBackground(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> Bool { background(x, y, width, height) >= 0.9 }
        let above = area.y >= 2 && isBackground(area.x, area.y - 2, area.width, 2)
        let below = image.height - bottom >= 2 && isBackground(area.x, bottom, area.width, 2)
        let before = area.x >= 2 && isBackground(area.x - 2, area.y, 2, area.height)
        let after = image.width - right >= 2 && isBackground(right, area.y, 2, area.height)
        return above && below || before && after
    }

    /// A shared screen ends in a straight line on every side. What only happens to be the largest thing in a slide of
    /// the same colour as the window does not, and cutting there would lose the rest.
    private func hasBorders(_ area: PixelArea) -> Bool {
        guard area.width > 6, area.height > 6 else { return false }
        func isSolid(_ background: (Int) -> Double) -> Bool { (0..<3).contains { background($0) <= 0.08 } }
        return isSolid { background(area.x, area.y + $0, area.width, 1) }
            && isSolid { background(area.x, area.y + area.height - 1 - $0, area.width, 1) }
            && isSolid { background(area.x + $0, area.y, 1, area.height) }
            && isSolid { background(area.x + area.width - 1 - $0, area.y, 1, area.height) }
    }
}
