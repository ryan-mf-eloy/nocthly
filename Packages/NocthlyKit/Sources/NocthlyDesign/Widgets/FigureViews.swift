import NocthlyCore
import SwiftUI

/// A number that is the point of the answer, or a series of them.
struct FigureView: View {
    let figure: WidgetModel.Figure

    var body: some View {
        if figure.style == .number { BigNumber(figure: figure) } else { SeriesChart(figure: figure) }
    }
}

private struct BigNumber: View {
    let figure: WidgetModel.Figure

    var body: some View {
        let format = FigureFormat(figure)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .lastTextBaseline, spacing: NTheme.Space.m) {
                if let value = figure.value {
                    Text(format.text(value))
                        .nText(.hero, NTheme.textPrimary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .nAnimation(.control, value: value)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                if let change = figure.change { ChangeLabel(text: format.change(change), isUp: change > 0, isGood: figure.isGood) }
                Spacer(minLength: NTheme.Space.l)
                if figure.points.count > 1 {
                    LineDrawing(values: figure.points.map(\.value), selected: nil).frame(width: 168, height: 40)
                }
            }
            if let label = figure.label { Text(label).nText(.caption, NTheme.textTertiary).lineLimit(1) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(figure.label ?? L("Número", "Number"))
        .accessibilityValue(spoken(format))
    }

    private func spoken(_ format: FigureFormat) -> String {
        [figure.value.map(format.text), figure.change.map { ($0 > 0 ? L("subiu ", "up ") : L("caiu ", "down ")) + format.change($0) }]
            .compactMap(\.self).joined(separator: ", ")
    }
}

private struct ChangeLabel: View {
    let text: String
    let isUp: Bool
    let isGood: Bool?

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: isUp ? "arrow.up" : "arrow.down").font(NTheme.Fonts.symbol(10, weight: .semibold))
            Text(text).nText(.label).monospacedDigit()
        }
        .foregroundStyle(isGood.map { $0 ? NTheme.success : NTheme.danger } ?? NTheme.textSecondary)
        .fixedSize()
    }
}

/// A line over time or bars side by side. The number above follows the pointer.
private struct SeriesChart: View {
    let figure: WidgetModel.Figure
    @State private var pointed: Int?
    private let height: CGFloat = 92

    var body: some View {
        let format = FigureFormat(figure)
        let points = figure.points
        // A line is about where it got to; bars have no such place until one is pointed at.
        let shown = pointed ?? (figure.style == .line ? points.count - 1 : nil)
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.s) {
                if let shown, points.indices.contains(shown) {
                    Text(format.text(points[shown].value))
                        .nText(.display, NTheme.textPrimary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(points[shown].label).nText(.caption, NTheme.textSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let label = figure.label { Text(label).nText(.caption, NTheme.textTertiary).lineLimit(1) }
            }
            .frame(minHeight: 28)
            drawing.frame(height: height)
            names
        }
        .nAnimation(.press, value: pointed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(figure.label ?? L("Gráfico", "Chart"))
        .accessibilityChildren {
            HStack {
                ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                    Rectangle().accessibilityLabel(point.label).accessibilityValue(format.text(point.value))
                }
            }
        }
    }

    private var drawing: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            Group {
                if figure.style == .line {
                    LineDrawing(values: figure.points.map(\.value), selected: pointed)
                } else {
                    BarDrawing(values: figure.points.map(\.value), selected: pointed)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    pointed = SeriesMath.index(at: point.x, width: width, count: figure.points.count, isBars: figure.style == .bars)
                case .ended: pointed = nil
                }
            }
        }
    }

    /// Both ends of a line, and every bar while there is room for its name.
    @ViewBuilder private var names: some View {
        let points = figure.points
        if figure.style == .bars, points.count <= 8 {
            HStack(spacing: 0) {
                ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                    Text(point.label)
                        .nText(.caption, index == pointed ? NTheme.textPrimary : NTheme.textTertiary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 2)
                }
            }
        } else {
            HStack {
                Text(points.first?.label ?? "").nText(.caption, NTheme.textTertiary)
                Spacer()
                Text(points.last?.label ?? "").nText(.caption, NTheme.textTertiary)
            }
            .lineLimit(1)
        }
    }
}

/// Draws itself from the left, once.
private struct LineDrawing: View {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @Environment(\.nEntrance) private var entrance
    @State private var isDrawn = false
    let values: [Double]
    let selected: Int?

    var body: some View {
        GeometryReader { proxy in
            // Room for the dot at the end.
            let frame = CGRect(origin: .zero, size: proxy.size).insetBy(dx: 4, dy: 5)
            let places = SeriesMath.places(of: values, in: frame)
            let end = selected.flatMap { places.indices.contains($0) ? places[$0] : nil } ?? places.last ?? .zero
            ZStack(alignment: .topLeading) {
                if selected != nil {
                    Rectangle().fill(NTheme.line).frame(width: 1, height: proxy.size.height).offset(x: end.x - 0.5)
                }
                SmoothLine(points: places)
                    .trim(from: 0, to: entrance ?? (isDrawn || reduceMotion ? 1 : 0))
                    .stroke(NTheme.textPrimary, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                Circle().fill(NTheme.textPrimary)
                    .frame(width: 7, height: 7)
                    .background { Circle().fill(NTheme.panel).padding(-2) }
                    .offset(x: end.x - 3.5, y: end.y - 3.5)
                    .opacity((entrance ?? 1) < 1 || !(isDrawn || reduceMotion) ? 0 : 1)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.42), value: isDrawn)
        }
        .onAppear { isDrawn = true }
        .accessibilityHidden(true)
    }
}

private struct BarDrawing: View {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @Environment(\.nEntrance) private var entrance
    @State private var isDrawn = false
    let values: [Double]
    let selected: Int?

    var body: some View {
        GeometryReader { proxy in
            let bars = SeriesMath.bars(of: values, in: proxy.size)
            let zero = SeriesMath.zero(of: values, height: proxy.size.height)
            ZStack(alignment: .topLeading) {
                ForEach(Array(bars.enumerated()), id: \.offset) { index, bar in
                    let isDown = values[index] < 0
                    UnevenRoundedRectangle(
                        topLeadingRadius: isDown ? 0 : 4, bottomLeadingRadius: isDown ? 4 : 0,
                        bottomTrailingRadius: isDown ? 4 : 0, topTrailingRadius: isDown ? 0 : 4, style: .continuous
                    )
                    .fill(NTheme.textPrimary.opacity(selected == nil ? 0.82 : selected == index ? 1 : 0.35))
                    .frame(width: bar.width, height: bar.height)
                    .scaleEffect(y: entrance ?? (isDrawn || reduceMotion ? 1 : 0), anchor: isDown ? .top : .bottom)
                    .offset(x: bar.minX, y: bar.minY)
                    .animation(NMotion.route.animation(reduced: reduceMotion).delay(NMotion.staggerDelay(at: index)), value: isDrawn)
                }
                Rectangle().fill(NTheme.line).frame(width: proxy.size.width, height: NTheme.hairline).offset(y: zero)
            }
        }
        .onAppear { isDrawn = true }
        .accessibilityHidden(true)
    }
}

/// Goes through every point without swinging beyond any of them, so it never shows a value that is not there.
private nonisolated struct SmoothLine: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        let slopes = SeriesMath.slopes(points)
        for index in points.indices.dropFirst() {
            let (from, to) = (points[index - 1], points[index])
            let third = (to.x - from.x) / 3
            path.addCurve(
                to: to, control1: CGPoint(x: from.x + third, y: from.y + slopes[index - 1] * third),
                control2: CGPoint(x: to.x - third, y: to.y - slopes[index] * third)
            )
        }
        return path
    }
}

/// Where the points of a series go.
nonisolated enum SeriesMath {
    static func places(of values: [Double], in frame: CGRect) -> [CGPoint] {
        guard let low = values.min(), let high = values.max() else { return [] }
        let step = values.count > 1 ? frame.width / CGFloat(values.count - 1) : 0
        return values.enumerated().map { index, value in
            // A flat series runs through the middle.
            let share = high > low ? (value - low) / (high - low) : 0.5
            return CGPoint(x: frame.minX + CGFloat(index) * step, y: frame.maxY - CGFloat(share) * frame.height)
        }
    }

    /// Bars always start at zero: their length is what is compared.
    static func bars(of values: [Double], in size: CGSize) -> [CGRect] {
        guard !values.isEmpty else { return [] }
        let step = size.width / CGFloat(values.count)
        let width = max(min(step - 2, step * 0.72, 44), 1)
        let scale = scale(of: values, height: size.height)
        let zero = zero(of: values, height: size.height)
        return values.enumerated().map { index, value in
            let length = max(CGFloat(abs(value)) * scale, value == 0 ? 0 : 1)
            return CGRect(x: (CGFloat(index) + 0.5) * step - width / 2, y: value < 0 ? zero : zero - length, width: width, height: length)
        }
    }

    static func zero(of values: [Double], height: CGFloat) -> CGFloat {
        CGFloat(max(values.max() ?? 0, 0)) * scale(of: values, height: height)
    }

    private static func scale(of values: [Double], height: CGFloat) -> CGFloat {
        let reach = max(values.max() ?? 0, 0) - min(values.min() ?? 0, 0)
        return reach > 0 ? height / CGFloat(reach) : 0
    }

    static func index(at x: CGFloat, width: CGFloat, count: Int, isBars: Bool) -> Int? {
        guard count > 0, width > 0 else { return nil }
        let place = isBars ? Int(x / (width / CGFloat(count))) : Int((x / width * CGFloat(max(count - 1, 1))).rounded())
        return min(max(place, 0), count - 1)
    }

    /// Slopes of a cubic that keeps the shape of the data (Fritsch and Carlson).
    static func slopes(_ points: [CGPoint]) -> [CGFloat] {
        guard points.count > 1 else { return points.map { _ in 0 } }
        let steps = zip(points, points.dropFirst()).map { $1.x > $0.x ? ($1.y - $0.y) / ($1.x - $0.x) : 0 }
        return points.indices.map { index in
            if index == 0 { return steps[0] }
            if index == points.count - 1 { return steps[index - 1] }
            let (before, after) = (steps[index - 1], steps[index])
            return before * after <= 0 ? 0 : 2 * before * after / (before + after)
        }
    }
}

/// Numbers as people of each language write them, with as many digits as the data has.
nonisolated struct FigureFormat {
    var figure: WidgetModel.Figure
    var locale: Locale
    private let digits: Int

    init(_ figure: WidgetModel.Figure, locale: Locale = AppLanguage.current.locale) {
        self.figure = figure
        self.locale = locale
        let values = [figure.value].compactMap(\.self) + figure.points.map(\.value)
        digits = values.map { Self.digits(of: $0) }.max() ?? 0
    }

    /// Up to two; large numbers have none.
    private static func digits(of value: Double) -> Int {
        guard abs(value) < 1000 else { return 0 }
        return (0...2).first { digits in
            let scaled = value * pow(10, Double(digits))
            return abs(scaled - scaled.rounded()) < 0.0001
        } ?? 2
    }

    func text(_ value: Double) -> String { figure.prefix + number(value) + figure.suffix }

    /// Without the sign, which is an arrow. The difference between two percentages is in points.
    func change(_ value: Double) -> String {
        let value = abs(value)
        if figure.isRelative { return number(value, digits: Self.digits(of: value)) + "%" }
        let suffix = figure.suffix == "%" ? L(" pt", " pt") : figure.suffix
        return figure.prefix + number(value, digits: max(digits, Self.digits(of: value))) + suffix
    }

    private func number(_ value: Double, digits: Int? = nil) -> String {
        let style = FloatingPointFormatStyle<Double>.number.locale(locale)
        if abs(value) >= 1_000_000 { return value.formatted(style.notation(.compactName).precision(.fractionLength(0...1))) }
        return value.formatted(style.precision(.fractionLength(digits ?? self.digits)))
    }
}
