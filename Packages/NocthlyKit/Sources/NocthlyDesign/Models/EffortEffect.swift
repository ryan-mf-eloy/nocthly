import NocthlyCore
import SwiftUI

/// What moves when a model thinks as hard as it can. Every maker has its own drawing, and every line of models its own
/// colours or shape in it.
public nonisolated struct EffortEffect: Hashable, Sendable {
    public enum Pattern: Hashable, Sendable, CaseIterable {
        /// Pixels that light up, with a face of pixels among them.
        case mosaic
        /// A screen of dots, by what it shows.
        case ripple, rays, hills, moon
        /// Slow light with sparks.
        case glow
    }

    public var pattern: Pattern
    /// Left end, middle, and the light of what moves.
    public var colors: [NColorValue]

    /// - Parameter model: decides before the service does, since one service can offer models of several makers.
    public init(_ model: ModelRef) {
        let words = Set(model.model.lowercased().split { !$0.isLetter }.map(String.init))
        func has(_ names: String...) -> Bool { !words.isDisjoint(with: names) }
        let service = model.backend.rawValue.lowercased()
        func served(by names: String...) -> Bool { names.contains { service.contains($0) } }

        if has("claude", "fable", "mythos", "opus", "sonnet", "haiku") {
            self = Self.claude(has)
        } else if has("gpt", "codex", "astra", "sol", "terra", "luna") {
            self = Self.gpt(has)
        } else if has("gemini", "gemma") {
            self = Self.gemini(has)
        } else if served(by: "claude", "anthropic") {
            self = Self.claude(has)
        } else if served(by: "codex", "openai") {
            self = Self.gpt(has)
        } else if served(by: "gemini", "antigravity") {
            self = Self.gemini(has)
        } else {
            self.init(.ripple, "#101114", "#1C1E24", "#FFFFFF")
        }
    }

    private init(_ pattern: Pattern, _ colors: String...) {
        self.pattern = pattern
        self.colors = colors.compactMap { NColorValue(hex: $0) }
    }

    private static func claude(_ has: (String...) -> Bool) -> Self {
        if has("fable", "mythos") { return Self(.mosaic, "#2B1230", "#5A2456", "#F2A6C8", "#F6C98A") }
        if has("sonnet") { return Self(.mosaic, "#101F45", "#22407E", "#8FB7FF", "#F0A88C") }
        if has("haiku") { return Self(.mosaic, "#0C2A2A", "#17504A", "#7FE0C2", "#F0C48C") }
        return Self(.mosaic, "#231A4D", "#40318A", "#A99BFF", "#F0A88C")
    }

    private static func gpt(_ has: (String...) -> Bool) -> Self {
        if has("sol") { return Self(.rays, "#1B1206", "#2A1C08", "#FFD48A") }
        if has("terra") { return Self(.hills, "#0A1710", "#10261A", "#9BE8B4") }
        if has("luna") { return Self(.moon, "#0C1220", "#141D33", "#C6D8FF") }
        return Self(.ripple, "#0D0D0F", "#17171B", "#FFFFFF")
    }

    private static func gemini(_ has: (String...) -> Bool) -> Self {
        if has("neon") { return Self(.glow, "#1E1F8F", "#7A2BE2", "#FF5FC8") }
        if has("helium") { return Self(.glow, "#0E4F6E", "#1C8FB8", "#9FF0E0") }
        if has("flash", "lite", "hydrogen") { return Self(.glow, "#123A7A", "#2F7BE8", "#8FD0FF") }
        return Self(.glow, "#2A55D8", "#6B5BFF", "#F0806E")
    }

    // MARK: What each cell shows

    /// A fixed random number for a cell, from 0 to 1.
    static func chance(_ x: Int, _ y: Int, _ salt: Int = 0) -> Double {
        let value = sin(Double(x) * 127.1 + Double(y) * 311.7 + Double(salt) * 74.7) * 43758.5453
        return value - value.rounded(.down)
    }

    /// How lit a pixel of the mosaic is, from 0 to 1. Each one has its own pace.
    static func beat(_ column: Int, _ row: Int, time: TimeInterval) -> Double {
        let chance = chance(column, row)
        return 0.5 + 0.5 * sin(time * (0.8 + 1.8 * chance) + chance * 40)
    }

    /// How lit a dot of the sky around the moon is, from 0 to 1. Few of them are stars.
    static func star(_ column: Int, _ row: Int, x: Double, time: TimeInterval) -> Double {
        guard x > 0.28, chance(column, row) > 0.955 else { return 0 }
        let twinkle = 0.5 + 0.5 * sin(time * (1 + 2 * chance(column, row, 2)) + Double(column))
        return min((x - 0.28) / 0.45, 1) * (0.25 + 0.5 * twinkle)
    }

    /// How lit a point of the band is, from 0 to 1.
    /// - Parameters:
    ///   - x: 0 at the left end, 1 at the right.
    ///   - point: in points from the centre of the drawing, which sits near the right end.
    static func light(_ pattern: Pattern, x: Double, point: CGPoint, time: TimeInterval) -> Double {
        let distance = hypot(point.x, point.y)
        // The name of the level is at the left, on a quiet ground.
        let fade = min(max((x - 0.3) / 0.45, 0), 1)
        let value: Double = switch pattern {
        case .ripple:
            (0.5 + 0.5 * sin(distance / 9 - time * 2.4)) * max(1 - distance / 190, 0.12)
        case .rays:
            distance < 9 ? 1 : (0.5 + 0.5 * sin(atan2(point.y, point.x) * 10 + time * 1.1)) * max(1 - (distance - 9) / 110, 0.06)
        case .hills:
            {
                let height = 7 * sin(point.x / 26 + time * 0.9) + 4 * sin(point.x / 11 - time * 1.3)
                return point.y > height ? min(0.35 + (point.y - height) / 22, 1) : max(0.1 - (height - point.y) / 200, 0)
            }()
        case .moon:
            // The shadow goes slowly from one side to the other.
            distance > 16 ? 0 : hypot(point.x - 7 - 5 * sin(time * 0.6), point.y + 3) < 14 ? 0.16 : 1
        case .mosaic, .glow: 0
        }
        return value * fade
    }
}

/// The band of a level that is the last one: its name, and the drawing of the model.
struct EffortBand: View {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var start = Date.now
    let title: String
    let effect: EffortEffect

    static let height: CGFloat = 42

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            // Without motion, a moment in which the drawing is whole.
            let time = reduceMotion ? 4 : context.date.timeIntervalSince(start)
            Canvas { graphics, size in EffortDrawing(effect: effect, time: time).draw(in: &graphics, size: size) }
        }
        .background { LinearGradient(colors: ground, startPoint: .leading, endPoint: .trailing) }
        .overlay(alignment: .leading) {
            Text(title).nText(.title, NTheme.textPrimary).padding(.leading, NTheme.Space.m + 2)
        }
        .frame(height: Self.height)
        .clipShape(RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous))
        .onChange(of: effect) { start = .now }
        .accessibilityHidden(true)
    }

    private var ground: [Color] { effect.colors.prefix(2).map(\.color) }
}

private nonisolated struct EffortDrawing {
    let effect: EffortEffect
    let time: TimeInterval

    /// Comes in from the right in the first half second.
    private func reveal(_ x: Double) -> Double { min(max((time / 0.55 - (1 - x)) * 2.2, 0), 1) }

    private var light: NColorValue { effect.colors.count > 2 ? effect.colors[2] : NColorValue(white: 1) }

    func draw(in graphics: inout GraphicsContext, size: CGSize) {
        switch effect.pattern {
        case .mosaic: mosaic(&graphics, size)
        case .glow: glow(&graphics, size)
        case .ripple, .rays, .hills, .moon: dots(&graphics, size)
        }
    }

    private func mosaic(_ graphics: inout GraphicsContext, _ size: CGSize) {
        let side: CGFloat = 7, warm = effect.colors.last ?? light, center = CGPoint(x: size.width - 40, y: size.height / 2)
        for column in 0...Int(size.width / side) {
            let x = Double(column) * side / size.width
            let base = max((x - 0.34) * 1.3, 0) * reveal(x)
            guard base > 0 else { continue }
            for row in 0...Int(size.height / side) {
                let beat = EffortEffect.beat(column, row, time: time)
                let color = EffortEffect.chance(column, row, 1) > 0.82 ? warm : light
                let place = CGPoint(x: CGFloat(column) * side + 0.5, y: CGFloat(row) * side + 0.5)
                // Quieter around the face, or it would be lost among them.
                let near = hypot(place.x + side / 2 - center.x, (place.y + side / 2 - center.y) * 1.1)
                let calm = 0.28 + 0.72 * min(max((near - 14) / 10, 0), 1)
                graphics.fill(
                    Path(CGRect(x: place.x, y: place.y, width: side - 1, height: side - 1)),
                    with: .color(color.withOpacity(min(base * (0.25 + 0.75 * beat), 0.85) * calm).color)
                )
            }
        }
        face(&graphics, center, opacity: reveal(0.85))
    }

    /// The face of the app in pixels, nodding to the beat.
    private func face(_ graphics: inout GraphicsContext, _ center: CGPoint, opacity: Double) {
        let isBlinking = time.truncatingRemainder(dividingBy: 3.4) > 3.24
        let eyes = isBlinking ? ["............", "............", "..#......#.."] : ["..#......#..", "..#......#..", "..#......#.."]
        let rows = eyes + ["......#.....", ".....##.....", "............", "..#......#..", "...######..."]
        let pixel: CGFloat = 3, nod = (sin(time * 3.2) * 1.4).rounded()
        for (row, line) in rows.enumerated() {
            for (column, mark) in line.enumerated() where mark == "#" {
                let place = CGPoint(
                    x: center.x + (CGFloat(column) - 6) * pixel, y: center.y + (CGFloat(row) - CGFloat(rows.count) / 2) * pixel + nod
                )
                graphics.fill(
                    Path(CGRect(x: place.x, y: place.y, width: pixel - 0.4, height: pixel - 0.4)),
                    with: .color(Color.white.opacity(opacity))
                )
            }
        }
    }

    private func dots(_ graphics: inout GraphicsContext, _ size: CGSize) {
        let step: CGFloat = 4.2, center = CGPoint(x: size.width - 48, y: size.height / 2)
        for column in 0...Int(size.width / step) {
            let x = Double(column) * step / size.width, shown = reveal(x)
            guard shown > 0, x > 0.28 else { continue }
            for row in 0...Int(size.height / step) {
                let place = CGPoint(x: (CGFloat(column) + 0.5) * step, y: (CGFloat(row) + 0.5) * step)
                var value = shown * EffortEffect.light(
                    effect.pattern, x: x, point: CGPoint(x: place.x - center.x, y: place.y - center.y), time: time
                )
                if effect.pattern == .moon, value < 0.05 { value = max(value, shown * EffortEffect.star(column, row, x: x, time: time)) }
                let radius = 1.75 * CGFloat(value)
                guard radius > 0.2 else { continue }
                graphics.fill(
                    Path(ellipseIn: CGRect(x: place.x - radius, y: place.y - radius, width: 2 * radius, height: 2 * radius)),
                    with: .color(light.withOpacity(0.35 + 0.65 * value).color)
                )
            }
        }
    }

    private func glow(_ graphics: inout GraphicsContext, _ size: CGSize) {
        graphics.drawLayer { layer in
            layer.addFilter(.blur(radius: 16))
            for index in 0..<3 {
                let phase = time * (0.35 + 0.12 * Double(index)) + Double(index) * 2.1
                let color = index == 1 ? effect.colors[1].mixed(with: NColorValue(white: 1), by: 0.2) : light
                let place = CGPoint(
                    x: size.width * (0.62 + 0.17 * Double(index) + 0.1 * sin(phase)), y: size.height * (0.5 + 0.45 * cos(phase * 1.3))
                )
                layer.fill(
                    Path(ellipseIn: CGRect(x: place.x - 44, y: place.y - 24, width: 88, height: 48)),
                    with: .color(color.withOpacity(0.75 * reveal(0.7)).color)
                )
            }
        }
        for index in 0..<6 {
            let pulse = pow(max(sin(time * (0.9 + 0.2 * Double(index)) + Double(index) * 1.7), 0), 2)
            let place = CGPoint(
                x: size.width * (0.52 + 0.45 * EffortEffect.chance(index, 3)), y: size.height * (0.2 + 0.6 * EffortEffect.chance(index, 8))
            )
            let radius = (3 + 5 * EffortEffect.chance(index, 5)) * (0.35 + 0.65 * pulse)
            graphics.fill(Self.spark(at: place, radius: radius), with: .color(Color.white.opacity(pulse * reveal(place.x / size.width))))
        }
    }

    /// A star of four points.
    private static func spark(at center: CGPoint, radius: CGFloat) -> Path {
        var path = Path()
        let tips = [CGPoint(x: 0, y: -1), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: -1, y: 0)]
        func place(_ point: CGPoint, _ scale: CGFloat = 1) -> CGPoint {
            CGPoint(x: center.x + point.x * radius * scale, y: center.y + point.y * radius * scale)
        }
        path.move(to: place(tips[0]))
        for index in 1...4 {
            let next = tips[index % 4], last = tips[index - 1]
            path.addQuadCurve(to: place(next), control: place(CGPoint(x: last.x + next.x, y: last.y + next.y), 0.14))
        }
        path.closeSubpath()
        return path
    }
}
