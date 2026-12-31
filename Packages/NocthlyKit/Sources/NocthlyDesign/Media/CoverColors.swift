import Foundation

/// Three colours taken from a cover, for what is around it, and one for small marks on black.
///
/// Pure: pixels in, numbers out. `CoverStore` runs it away from the main thread and keeps the answer.
public nonisolated struct CoverColors: Hashable, Sendable {
    /// Behind white text, the most present first: deep, and never louder than the cover itself.
    public var first: NColorValue
    public var second: NColorValue
    public var third: NColorValue
    /// Light enough to be seen on the panel, such as the bars beside the closed notch.
    public var mark: NColorValue

    /// How much of them may show on the panel for secondary text to stay readable everywhere.
    public static let strength = 0.72

    public init(first: NColorValue, second: NColorValue, third: NColorValue, mark: NColorValue) {
        self.first = first
        self.second = second
        self.third = third
        self.mark = mark
    }

    /// - Parameter pixels: sRGB, four bytes each with the opacity last. A small copy of the picture is plenty.
    public init(pixels: [UInt8]) {
        var hues = [Shade](repeating: Shade(), count: Self.steps), light = 0.0, count = 0.0
        for start in stride(from: 0, to: pixels.count - 3, by: 4) where pixels[start + 3] > 127 {
            let color = PerceivedColor(
                red: Double(pixels[start]) / 255, green: Double(pixels[start + 1]) / 255, blue: Double(pixels[start + 2]) / 255
            )
            count += 1
            light += color.lightness
            // What is almost grey, black or white has a hue only on paper.
            guard color.chroma > 0.035, color.lightness > 0.16, color.lightness < 0.97 else { continue }
            hues[Int(color.hue / (2 * .pi) * Double(Self.steps)) % Self.steps].add(color)
        }
        // A small red logo on black still makes the cover red. A few stray pixels do not.
        guard count > 0, let first = Self.strongest(in: hues, awayFrom: []), first.weight / count > 0.0022 else {
            self.init(grey: count > 0 ? light / count : 0)
            return
        }
        let second = Self.strongest(in: hues, awayFrom: [first.color.hue]).flatMap { $0.weight > first.weight * 0.1 ? $0 : nil }
        let third = second.flatMap { second in
            Self.strongest(in: hues, awayFrom: [first.color.hue, second.color.hue]).flatMap { $0.weight > first.weight * 0.06 ? $0 : nil }
        }
        self.init(first.color, second?.color, third?.color)
    }

    /// Around a single colour, such as the one of an app.
    public init(tint: NColorValue) {
        let color = PerceivedColor(red: tint.red, green: tint.green, blue: tint.blue)
        if color.chroma > 0.035 { self.init(color, nil, nil) } else { self.init(grey: color.lightness) }
    }

    /// A cover in one colour gets its neighbours, so that the light around it is never flat.
    private init(_ first: PerceivedColor, _ second: PerceivedColor?, _ third: PerceivedColor?) {
        self.init(
            first: first.deep(0.45).value,
            second: (second ?? first.turned(by: -0.36)).deep(0.42).value,
            third: (third ?? (second ?? first).turned(by: 0.42)).deep(0.38).value,
            mark: first.bright.value
        )
    }

    private init(grey lightness: Double) {
        let base = 0.32 + 0.12 * lightness
        func grey(_ lightness: Double) -> NColorValue { PerceivedColor(lightness: lightness, chroma: 0, hue: 0).value }
        self.init(first: grey(base), second: grey(base - 0.05), third: grey(base - 0.09), mark: grey(0.9))
    }

    // MARK: Choosing

    /// Slices of the colour wheel, 15° each.
    private static let steps = 24
    /// Two hues closer than this read as one.
    private static let distance = 0.72

    /// The colours of one slice, added up.
    private struct Shade {
        var weight = 0.0
        private var lightness = 0.0, a = 0.0, b = 0.0

        /// How much of the picture it takes counts for more than how loud it is.
        mutating func add(_ color: PerceivedColor) {
            let part = min(color.chroma, 0.18)
            weight += part
            lightness += part * color.lightness
            a += part * color.chroma * cos(color.hue)
            b += part * color.chroma * sin(color.hue)
        }

        static func + (lhs: Shade, rhs: Shade) -> Shade {
            var sum = lhs
            sum.weight += rhs.weight
            sum.lightness += rhs.lightness
            sum.a += rhs.a
            sum.b += rhs.b
            return sum
        }

        var color: PerceivedColor {
            let (a, b) = (a / weight, b / weight)
            return PerceivedColor(lightness: lightness / weight, chroma: (a * a + b * b).squareRoot(), hue: PerceivedColor.angle(atan2(b, a)))
        }
    }

    /// A colour often falls on the line between two slices, so each is read with its neighbours.
    private static func strongest(in hues: [Shade], awayFrom taken: [Double]) -> (color: PerceivedColor, weight: Double)? {
        hues.indices.lazy
            .map { hues[($0 + steps - 1) % steps] + hues[$0] + hues[($0 + 1) % steps] }
            .filter { $0.weight > 0 }
            .map { (color: $0.color, weight: $0.weight) }
            .filter { shade in taken.allSatisfy { PerceivedColor.gap(shade.color.hue, $0) > distance } }
            .max { $0.weight < $1.weight }
    }
}

/// A colour as the eye orders it (OKLCH): two with the same lightness look equally light, whatever the hue.
nonisolated struct PerceivedColor: Hashable, Sendable {
    /// From 0 to 1.
    var lightness: Double
    /// 0 is grey. The loudest colours of sRGB are around 0.3.
    var chroma: Double
    /// In radians, from 0 to 2π.
    var hue: Double

    init(lightness: Double, chroma: Double, hue: Double) {
        self.lightness = lightness
        self.chroma = chroma
        self.hue = hue
    }

    init(red: Double, green: Double, blue: Double) {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        let (r, g, b) = (linear(red), linear(green), linear(blue))
        let long = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let medium = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let short = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let x = 1.9779984951 * long - 2.4285922050 * medium + 0.4505937099 * short
        let y = 0.0259040371 * long + 0.7827717662 * medium - 0.8086757660 * short
        self.init(
            lightness: 0.2104542553 * long + 0.7936177850 * medium - 0.0040720468 * short,
            chroma: (x * x + y * y).squareRoot(), hue: Self.angle(atan2(y, x))
        )
    }

    /// The nearest one that a screen can show: the hue and the lightness stay, the chroma gives way.
    var value: NColorValue {
        var color = self
        for _ in 0..<24 {
            let (red, green, blue) = color.linear
            if [red, green, blue].allSatisfy({ (-0.0005...1.0005).contains($0) }) { break }
            color.chroma *= 0.92
        }
        func encoded(_ value: Double) -> Double {
            let value = min(max(value, 0), 1)
            return value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055
        }
        let (red, green, blue) = color.linear
        return NColorValue(red: encoded(red), green: encoded(green), blue: encoded(blue))
    }

    private var linear: (Double, Double, Double) {
        let x = chroma * cos(hue), y = chroma * sin(hue)
        let long = pow(lightness + 0.3963377774 * x + 0.2158037573 * y, 3)
        let medium = pow(lightness - 0.1055613458 * x - 0.0638541728 * y, 3)
        let short = pow(lightness - 0.0894841775 * x - 1.2914855480 * y, 3)
        return (
            4.0767416621 * long - 3.3077115913 * medium + 0.2309699292 * short,
            -1.2684380046 * long + 2.6097574011 * medium - 0.3413193965 * short,
            -0.0041960863 * long - 0.7034186147 * medium + 1.7076147010 * short
        )
    }

    /// For behind text. A dark yellow turns to olive, which no cover has, so it goes towards amber on the way down.
    func deep(_ target: Double) -> PerceivedColor {
        let amber = 1.15, green = 2.2
        let warm = hue > amber && hue < green ? amber + (hue - amber) * (hue - amber) / (green - amber) : hue
        return PerceivedColor(lightness: target, chroma: min(max(chroma * 1.1, 0.03), 0.15), hue: warm)
    }

    /// For small things on black.
    var bright: PerceivedColor {
        PerceivedColor(lightness: max(lightness, 0.8), chroma: min(max(chroma, 0.05), 0.17), hue: hue)
    }

    func turned(by angle: Double) -> PerceivedColor {
        PerceivedColor(lightness: lightness, chroma: chroma, hue: Self.angle(hue + angle))
    }

    static func angle(_ value: Double) -> Double {
        let turn = value.truncatingRemainder(dividingBy: 2 * .pi)
        return turn < 0 ? turn + 2 * .pi : turn
    }

    static func gap(_ one: Double, _ other: Double) -> Double {
        let gap = abs(one - other)
        return min(gap, 2 * .pi - gap)
    }
}
