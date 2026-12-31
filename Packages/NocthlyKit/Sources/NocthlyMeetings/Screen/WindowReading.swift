import Foundation
import NocthlyCore

/// What two small pictures of a meeting window, a few seconds apart, say about it. Everything here is cheap; reading
/// the text is not, and only happens when this says that it is worth it.
struct WindowReading: Hashable, Sendable {
    /// Where a screen may be shown, when its borders are clear.
    let stage: PixelArea?
    /// Part that changed since the previous picture. People always move a little; a slide does not.
    let moved: Double
    /// Part that has one of the two commonest tones: the paper of a slide, the background of an app. Cameras have
    /// every tone.
    let paper: Double
    /// Part with hard edges, such as text and lines. A name under a photo is little of it.
    let ink: Double
    let hash: PerceptualHash

    /// Sides of the squares that are counted.
    private static let cell = 10

    /// - Parameter previous: a picture of the same size.
    init(_ image: GreyImage, previous: GreyImage) {
        let stage = StageFinder.find(in: image), area = stage ?? PixelArea(all: image)
        self.stage = stage
        hash = PerceptualHash(image, area: area)
        paper = Self.paper(image, area)

        var cells = 0, movedCells = 0, inkCells = 0
        for top in stride(from: area.y, to: max(area.y + 1, area.y + area.height - Self.cell + 1), by: Self.cell) {
            for left in stride(from: area.x, to: max(area.x + 1, area.x + area.width - Self.cell + 1), by: Self.cell) {
                var changed = 0, edges = 0
                for y in top..<min(top + Self.cell, area.y + area.height) {
                    for x in left..<min(left + Self.cell, area.x + area.width) {
                        let index = y * image.width + x, value = Int(image.pixels[index])
                        if abs(value - Int(previous.pixels[index])) > 16 { changed += 1 }
                        if x + 1 < image.width, abs(value - Int(image.pixels[index + 1])) >= 40 { edges += 1 }
                        if y + 1 < image.height, abs(value - Int(image.pixels[index + image.width])) >= 40 { edges += 1 }
                    }
                }
                cells += 1
                if changed > 8 { movedCells += 1 }
                if edges >= 4 { inkCells += 1 }
            }
        }
        moved = Double(movedCells) / Double(max(cells, 1))
        ink = Double(inkCells) / Double(max(cells, 1))
    }

    /// Made by a computer and not by a camera. Somebody in front of a white wall gets to 0.45 of paper; slides, documents
    /// and code start at 0.75.
    var looksDrawn: Bool { paper >= 0.55 && ink >= 0.1 }
    var isStill: Bool { moved <= 0.05 }
    /// A pointer, a small video inside a slide or the camera of whoever presents over it.
    var isAlmostStill: Bool { moved <= 0.2 }

    private static func paper(_ image: GreyImage, _ area: PixelArea) -> Double {
        var counts = [Int](repeating: 0, count: 256)
        for y in area.y..<(area.y + area.height) {
            for index in (y * image.width + area.x)..<(y * image.width + area.x + area.width) { counts[Int(image.pixels[index])] += 1 }
        }
        /// Takes the commonest tone and those beside it away.
        func takePeak() -> Int {
            guard let peak = counts.indices.max(by: { counts[$0] < counts[$1] }) else { return 0 }
            let tones = max(0, peak - 4)...min(255, peak + 4)
            defer { for tone in tones { counts[tone] = 0 } }
            return tones.reduce(0) { $0 + counts[$1] }
        }
        return Double(takePeak() + takePeak()) / Double(area.size)
    }
}
