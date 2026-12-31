import CoreGraphics
import Foundation

/// One light of a drawing made of particles.
nonisolated struct EffortLight: Equatable {
    enum Shape: Equatable {
        case dot, glow
        /// Of four points, as the mark of Gemini.
        case star
        case ring(width: CGFloat)
        case line(to: CGPoint, width: CGFloat)
        /// Comes out of nothing and ends in the light.
        case tail(to: CGPoint, width: CGFloat)
        /// Shows up from left to right between two places, or is all there.
        case curve([CGPoint], width: CGFloat, from: CGFloat, to: CGFloat)
        /// A strip of an aurora, brightest near its foot.
        case veil(CGSize)
    }

    var shape: Shape
    /// The centre, or the first point.
    var place: CGPoint
    var radius: CGFloat = 0
    var color: NColorValue
}

/// What Gemini draws: what each model is named after, in particles. Every particle is a function of the time alone, so
/// nothing is kept between two frames, and one that starts over is out of sight when it does.
nonisolated extension EffortEffect {
    static func gemini(_ has: (String...) -> Bool) -> Self {
        if has("carbon") { return Self(.lattice, "#0F1535", "#231F5C", "#7FB0FF", "#A78BFF", "#FF9C8C") }
        if has("neon") { return Self(.tubes, "#170A34", "#331050", "#FF5FC8", "#6FA8FF") }
        if has("helium") { return Self(.bubbles, "#07303F", "#0E5468", "#A6F5E6", "#8FD0FF") }
        if has("hydrogen") { return Self(.orbit, "#0A1638", "#142C6B", "#8FC0FF") }
        if has("lite") { return Self(.sparkler, "#0A2740", "#124A68", "#A8E6FF", "#FFE3A0") }
        if has("flash") { return Self(.streaks, "#0B255C", "#1746A0", "#8FD0FF", "#FFE08A") }
        return Self(.aurora, "#0D1533", "#1B2350", "#5B93FF", "#A07BFF", "#F07C86", "#F7C36B")
    }

    /// The lights of the drawing at a moment, from back to front. Empty for the makers that draw something else.
    /// - Parameter isSmall: in the chip, where the words take most of the room.
    func lights(in size: CGSize, at time: TimeInterval, isSmall: Bool = false) -> [EffortLight] {
        guard size.width > 0, size.height > 0 else { return [] }
        let stage = Stage(size: size, time: time, isSmall: isSmall, colors: Array(colors.dropFirst(2)))
        return switch pattern {
        case .lattice: stage.lattice()
        case .tubes: stage.tubes()
        case .bubbles: stage.bubbles()
        case .orbit: stage.orbit()
        case .streaks: stage.streaks()
        case .sparkler: stage.sparkler()
        case .aurora: stage.aurora()
        case .mosaic, .ripple, .rays, .hills, .moon: []
        }
    }
}

private nonisolated struct Stage {
    let size: CGSize
    let time: TimeInterval
    let isSmall: Bool
    let colors: [NColorValue]
    /// The drawings are thought of in a band 42 points tall.
    let unit: CGFloat
    let center: CGPoint

    private static let white = NColorValue(white: 1)

    init(size: CGSize, time: TimeInterval, isSmall: Bool, colors: [NColorValue]) {
        self.size = size
        self.time = time
        self.isSmall = isSmall
        self.colors = colors.isEmpty ? [Self.white] : colors
        unit = size.height / 42
        center = CGPoint(x: size.width - (isSmall ? 26 : 48) * unit, y: size.height / 2)
    }

    // MARK: Pieces

    private func chance(_ x: Int, _ y: Int, _ salt: Int = 0) -> Double { EffortEffect.chance(x, y, salt) }
    private func wave(_ value: Double) -> Double { 0.5 + 0.5 * sin(value) }

    /// The words are at the left, on a quiet ground.
    private func quiet(_ x: CGFloat) -> Double {
        let way = min(max((x / size.width - (isSmall ? 0.38 : 0.28)) / 0.42, 0), 1)
        return way * way * (3 - 2 * way)
    }

    private func blend(_ fraction: Double) -> NColorValue {
        guard colors.count > 1 else { return colors[0] }
        let place = min(max(fraction, 0), 1) * Double(colors.count - 1), index = min(Int(place), colors.count - 2)
        return colors[index].mixed(with: colors[index + 1], by: place - Double(index))
    }

    private func whiter(_ color: NColorValue, _ fraction: Double) -> NColorValue { color.mixed(with: Self.white, by: fraction) }

    /// Where a particle is in its life, from 0 to 1, and how many it had before this one.
    private func life(_ value: Double) -> (turn: Int, age: Double) {
        let turn = value.rounded(.down)
        return (Int(turn), value - turn)
    }

    private func dot(_ place: CGPoint, _ radius: CGFloat, _ color: NColorValue, _ opacity: Double) -> EffortLight {
        EffortLight(shape: .dot, place: place, radius: radius, color: color.withOpacity(opacity))
    }

    private func glow(_ place: CGPoint, _ radius: CGFloat, _ color: NColorValue, _ opacity: Double) -> EffortLight {
        EffortLight(shape: .glow, place: place, radius: radius, color: color.withOpacity(opacity))
    }

    private func star(_ place: CGPoint, _ radius: CGFloat, _ color: NColorValue, _ opacity: Double) -> EffortLight {
        EffortLight(shape: .star, place: place, radius: radius, color: color.withOpacity(opacity))
    }

    // MARK: Drawings

    /// Carbon: a sheet of graphene that breathes, with charge going through its atoms.
    func lattice() -> [EffortLight] {
        let bond = 8.6 * unit, width = bond * 3.0.squareRoot() / 2
        let columns = Int((size.width / width).rounded(.up)) + 1, rows = Int((size.height / (1.5 * bond)).rounded(.up)) + 1
        func atom(_ column: Int, _ row: Int) -> CGPoint {
            CGPoint(
                x: CGFloat(column) * width,
                y: (CGFloat(row) * 1.5 - 0.75 + ((column + row) % 2 == 1 ? 0.5 : 0)) * bond + 1.6 * unit * sin(Double(column) / 7 - time * 0.9)
            )
        }
        func charge(_ column: Int, _ row: Int) -> Double {
            let chance = chance(column, row), place = atom(column, row), distance = hypot(place.x - center.x, place.y - center.y) / unit
            let spark = pow(wave(time * (0.7 + 1.3 * chance) + chance * 40), 7), ring = pow(wave(distance / 15 - time * 1.7), 10)
            return min(0.12 + 0.75 * spark + 0.6 * ring * max(1 - distance / 170, 0), 1)
        }
        var lights: [EffortLight] = []
        for row in 0..<rows {
            for column in Int(size.width * 0.26 / width)..<columns {
                let place = atom(column, row), quiet = quiet(place.x)
                guard quiet > 0.02 else { continue }
                let value = charge(column, row), color = blend((place.x / size.width - 0.35) / 0.65)
                for (nextColumn, nextRow) in (column + row) % 2 == 1 ? [(column + 1, row), (column, row + 1)] : [(column + 1, row)] {
                    let shared = min(value, charge(nextColumn, nextRow))
                    lights.append(EffortLight(
                        shape: .line(to: atom(nextColumn, nextRow), width: 0.7 * unit), place: place,
                        color: color.withOpacity(quiet * (0.16 + 0.5 * shared))
                    ))
                }
                if value > 0.45 { lights.append(glow(place, 7 * unit * value, color, quiet * 0.55 * (value - 0.35))) }
                lights.append(dot(place, (0.8 + 1.1 * value) * unit, whiter(color, 0.75 * value), quiet * (0.35 + 0.65 * value)))
            }
        }
        return lights
    }

    /// Neon: two tubes that hum, and what runs inside of them, each way.
    func tubes() -> [EffortLight] {
        var lights: [EffortLight] = []
        for tube in 0..<2 {
            let color = colors[tube % colors.count], side: Double = tube == 0 ? 1 : -1
            func point(_ x: CGFloat) -> CGPoint {
                CGPoint(x: x, y: center.y + side * 9.5 * unit * sin(x / (23 * unit) + 0.5 * sin(time * 0.35)))
            }
            let points = stride(from: size.width * 0.24, through: size.width + 4, by: 3 * unit).map(point)
            let hum = 0.93 + 0.07 * sin(time * 9 + Double(tube) * 2) * sin(time * 3.1 + Double(tube))
            let glass: [(width: CGFloat, opacity: Double)] = [(14, 0.05), (10, 0.07), (7, 0.1), (4.6, 0.16), (2.8, 0.7)]
            for layer in glass {
                lights.append(EffortLight(
                    shape: .curve(points, width: layer.width * unit, from: size.width * (isSmall ? 0.36 : 0.28), to: size.width * (isSmall ? 0.8 : 0.66)),
                    place: center, color: color.withOpacity(layer.opacity * hum)
                ))
            }
            lights.append(EffortLight(
                shape: .curve(points, width: 1.1 * unit, from: size.width * (isSmall ? 0.4 : 0.3), to: size.width * (isSmall ? 0.86 : 0.72)),
                place: center, color: whiter(color, 0.8).withOpacity(0.9 * hum)
            ))
            for index in 0..<9 {
                let way = life(time * (0.16 + 0.12 * chance(index, tube)) + chance(index, tube, 3)).age
                let place = point(size.width * (tube == 0 ? 0.25 + 0.8 * way : 1.05 - 0.8 * way)), quiet = quiet(place.x)
                guard quiet > 0.03 else { continue }
                lights.append(glow(place, 9 * unit, whiter(color, 0.25), quiet * 0.7))
                lights.append(dot(place, 1.9 * unit, Self.white, quiet))
            }
        }
        return lights
    }

    /// Helium: light bubbles that go up and sway.
    func bubbles() -> [EffortLight] {
        var lights = [glow(CGPoint(x: size.width * 0.8, y: size.height * 1.15), 64 * unit, colors[0], 0.28)]
        for index in 0..<30 {
            let (turn, age) = life(time / (3.4 + 3.6 * chance(index, 1)) + chance(index, 2))
            let volume = pow(chance(index, turn, 5), 2), radius = (1.1 + 5.6 * volume) * unit * (0.7 + 0.3 * age)
            let sway = (2 + 2.5 * chance(index, 4)) * unit * sin(time * (0.9 + chance(index, 6)) + Double(index))
            let place = CGPoint(
                x: size.width * (0.36 + 0.64 * chance(index, turn, 7).squareRoot()) + sway,
                y: size.height + radius - (size.height + 2 * radius) * age
            )
            let quiet = quiet(place.x)
            guard quiet > 0.03 else { continue }
            let color = blend(chance(index, 9)), opacity = quiet * (0.55 + 0.45 * chance(index, 8))
            lights.append(glow(place, radius, color, opacity * 0.32))
            lights.append(EffortLight(
                shape: .ring(width: max(0.55 * unit, 0.16 * radius)), place: place, radius: radius, color: color.withOpacity(opacity * 0.85)
            ))
            if radius > 2 * unit {
                lights.append(dot(CGPoint(x: place.x - radius * 0.36, y: place.y - radius * 0.38), radius * 0.2, Self.white, opacity * 0.95))
            }
        }
        return lights
    }

    /// Hydrogen: one electron around its nucleus, in the cloud of where it could be.
    func orbit() -> [EffortLight] {
        let color = colors[0]
        var lights = [glow(center, 58 * unit, color, 0.3)]
        for index in 0..<120 {
            let far = chance(index, 2), angle = chance(index, 1) * 2 * .pi + time * 0.1 * (1.4 - far), distance = (9 + 120 * pow(far, 1.5)) * unit
            let place = CGPoint(x: center.x + cos(angle) * distance * 1.35, y: center.y + sin(angle) * distance * 0.62)
            guard (0...size.height).contains(place.y), place.x <= size.width else { continue }
            let opacity = quiet(place.x) * wave(time * (0.8 + 1.6 * chance(index, 3)) + Double(index)) * 0.75
            lights.append(dot(place, (0.45 + 0.65 * chance(index, 4)) * unit, color, opacity))
        }
        let tilt = -0.32 + 0.1 * sin(time * 0.4), way = time * 2.6
        func point(_ angle: Double) -> CGPoint {
            let x = 36 * unit * cos(angle), y = 11.5 * unit * sin(angle)
            return CGPoint(x: center.x + x * cos(tilt) - y * sin(tilt), y: center.y + x * sin(tilt) + y * cos(tilt))
        }
        lights.append(EffortLight(
            shape: .curve((0...48).map { point(Double($0) * 2 * .pi / 48) }, width: 0.7 * unit, from: 0, to: 0), place: center,
            color: color.withOpacity(0.38)
        ))
        lights.append(glow(center, 15 * unit * (1 + 0.06 * sin(time * 2)), color, 0.95))
        lights.append(dot(center, 3.6 * unit, whiter(color, 0.8), 1))
        for step in stride(from: 26, to: 0, by: -1) {
            let value = 1 - Double(step) / 27
            lights.append(EffortLight(
                shape: .line(to: point(way - Double(step - 1) * 0.07), width: (0.5 + 2.9 * value) * unit), place: point(way - Double(step) * 0.07),
                color: whiter(color, value).withOpacity(0.85 * value * value)
            ))
        }
        lights.append(glow(point(way), 10 * unit, color, 0.9))
        lights.append(dot(point(way), 2.2 * unit, Self.white, 1))
        return lights
    }

    /// Flash: streaks that cross the band, and what they strike.
    func streaks() -> [EffortLight] {
        var lights: [EffortLight] = []
        for index in 0..<16 {
            let (turn, age) = life(time / (0.85 + 1.1 * chance(index, 1)) + chance(index, 2))
            let length = (22 + 46 * chance(index, turn, 3)) * unit, force = 0.5 + 0.5 * chance(index, turn, 6)
            let head = CGPoint(x: size.width * 0.2 + (size.width * 0.8 + length) * age, y: size.height * (0.08 + 0.84 * chance(index, turn, 4)))
            let quiet = quiet(head.x - length * 0.4), color = chance(index, turn, 5) > 0.7 ? colors[1 % colors.count] : colors[0]
            guard quiet > 0.02 else { continue }
            lights.append(EffortLight(
                shape: .tail(to: head, width: (1 + 1.3 * force) * unit), place: CGPoint(x: head.x - length, y: head.y),
                color: color.withOpacity(quiet * force)
            ))
            lights.append(glow(head, 8 * unit * force, color, quiet * 0.8 * force))
            lights.append(dot(head, (0.8 + 0.9 * force) * unit, Self.white, quiet * force))
        }
        for index in 0..<7 {
            let (turn, age) = life(time / (0.9 + 0.8 * chance(index, 11)) + chance(index, 12)), value = pow(sin(.pi * age), 2)
            let place = CGPoint(x: size.width * (0.45 + 0.52 * chance(index, turn, 13)), y: size.height * (0.15 + 0.7 * chance(index, turn, 14)))
            let radius = (2.5 + 4.5 * chance(index, turn, 15)) * unit * (0.4 + 0.6 * value)
            lights.append(star(place, radius, whiter(colors[1 % colors.count], 0.5), quiet(place.x) * value))
        }
        return lights
    }

    /// Flash-Lite: a sparkler, all of it small.
    func sparkler() -> [EffortLight] {
        var lights = [glow(center, 46 * unit, colors[0], 0.34)]
        for index in 0..<64 {
            let (turn, age) = life(time / (0.55 + 0.75 * chance(index, 1)) + chance(index, 2))
            let angle = 2 * .pi * chance(index, turn, 3), reach = (16 + 78 * pow(chance(index, turn, 4), 2)) * unit
            func point(_ age: Double) -> CGPoint {
                let distance = reach * (1 - pow(1 - age, 2))
                return CGPoint(x: center.x + cos(angle) * distance * 1.25, y: center.y + sin(angle) * distance * 0.75 + 5 * unit * age * age)
            }
            let place = point(age), value = (1 - age) * min(age * 12, 1) * quiet(place.x)
            guard value > 0.02 else { continue }
            let color = chance(index, turn, 5) > 0.62 ? colors[1 % colors.count] : colors[0]
            lights.append(EffortLight(
                shape: .tail(to: place, width: 1.1 * unit), place: point(max(age - 0.16, 0)), color: color.withOpacity(value * 0.9)
            ))
            lights.append(dot(place, (0.6 + 0.7 * chance(index, 6)) * unit, whiter(color, 0.6), value))
            if chance(index, turn, 7) > 0.8 {
                lights.append(star(place, (2.5 + 3 * chance(index, 8)) * unit * sin(.pi * age), Self.white, value))
            }
        }
        lights.append(glow(center, (9 + 1.2 * sin(time * 13) * sin(time * 4.7)) * unit, whiter(colors[1 % colors.count], 0.4), 0.95))
        lights.append(dot(center, 1.7 * unit, Self.white, 1))
        return lights
    }

    /// Pro, and whatever has no name of its own: an aurora in the colours of Gemini, with its star.
    func aurora() -> [EffortLight] {
        var lights: [EffortLight] = []
        let step = 2.5 * unit
        for column in Int(size.width * 0.24 / step)...Int(size.width / step) {
            let x = (CGFloat(column) + 0.5) * step, quiet = quiet(x), place = x / unit
            guard quiet > 0.02 else { continue }
            for curtain in 0..<2 {
                let order = Double(curtain), side: Double = curtain == 0 ? 1 : -1
                let foot = size.height * (0.74 + 0.1 * order)
                    + (6 * sin(place / 30 + side * time * 0.55 + order * 2) + 3 * sin(place / 13 - time * 0.8 + order)) * unit
                let height = (20 + 13 * sin(place / 19 + time * 0.7 * side + order * 3)) * unit
                let fold = 0.35 + 0.65 * wave(place / 7.5 + 2 * sin(place / 37 + time * 0.3) + side * time * 0.9)
                let color = blend((x / size.width - 0.3) / 0.7 + 0.12 * sin(time * 0.5 + order * 2))
                lights.append(EffortLight(
                    shape: .veil(CGSize(width: step, height: height + 3 * unit)), place: CGPoint(x: x - step / 2, y: foot - height),
                    color: color.withOpacity(quiet * fold * (curtain == 0 ? 0.6 : 0.75))
                ))
            }
        }
        for index in 0..<34 {
            let (turn, age) = life(time / (5 + 5 * chance(index, 1)) + chance(index, 2))
            let place = CGPoint(
                x: size.width * (0.34 + 0.64 * chance(index, turn, 3)) + 7 * unit * sin(time * 0.5 + Double(index)),
                y: size.height * (1.02 - 0.98 * age * (0.5 + 0.5 * chance(index, 4)))
            )
            let opacity = quiet(place.x) * sin(.pi * age) * wave(time * 2.2 + Double(index) * 3) * 0.9
            lights.append(dot(place, (0.5 + 0.7 * chance(index, 5)) * unit, whiter(blend(place.x / size.width), 0.6), opacity))
        }
        for index in 0..<5 {
            let (turn, age) = life(time / (3.2 + 1.6 * chance(index, 11)) + chance(index, 12)), value = pow(sin(.pi * age), 2)
            let place = CGPoint(
                x: size.width * (0.42 + 0.54 * (Double(index) + chance(index, turn, 13)) / 5) - 4 * unit * age,
                y: size.height * (0.16 + 0.56 * chance(index, turn, 14)) - 3 * unit * age
            )
            lights.append(glow(place, 9 * unit * value, Self.white, 0.35 * value * quiet(place.x)))
            lights.append(star(place, (3.5 + 4.5 * chance(index, turn, 15)) * unit * (0.4 + 0.6 * value), Self.white, quiet(place.x) * value))
        }
        return lights
    }
}
