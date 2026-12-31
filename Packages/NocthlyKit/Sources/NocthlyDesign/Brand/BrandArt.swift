import NocthlyCore
import SwiftUI

/// The mark of a service or an AI provider as vector layers, drawn without any background of its own.
public nonisolated struct BrandArt: Sendable {
    struct Layer: Sendable {
        var fill: Fill
        var isEvenOdd: Bool
        var path: Path
    }

    enum Fill: Hashable, Sendable {
        case solid(NColorValue)
        case gradient(BrandGradient)
    }

    let size: CGSize
    let layers: [Layer]

    /// - Parameter source: the format explained in `BrandArt+Sources.swift`.
    init?(source: String) {
        let lines = source.split(separator: "\n")
        let numbers = lines.first?.split(separator: " ").compactMap { Double($0) } ?? []
        guard numbers.count == 2 else { return nil }
        size = CGSize(width: numbers[0], height: numbers[1])
        layers = lines.dropFirst().compactMap { line in
            guard let space = line.firstIndex(of: " "), let path = Self.path(line[line.index(after: space)...]) else { return nil }
            var name = line[..<space]
            let isEvenOdd = name.first == "!"
            if isEvenOdd { name.removeFirst() }
            if let gradient = BrandGradient(rawValue: String(name.dropFirst())) {
                return Layer(fill: .gradient(gradient), isEvenOdd: isEvenOdd, path: path)
            }
            return NColorValue(hex: String(name)).map { Layer(fill: .solid($0), isEvenOdd: isEvenOdd, path: path) }
        }
        if layers.isEmpty || layers.count != lines.count - 1 { return nil }
    }

    /// Absolute M, L, C and Z only.
    static func path(_ text: Substring) -> Path? {
        var path = Path(), numbers: [Double] = [], command: UInt8?, digits: [UInt8] = []
        func point(_ index: Int) -> CGPoint { CGPoint(x: numbers[index], y: numbers[index + 1]) }

        func endNumber() -> Bool {
            guard !digits.isEmpty else { return true }
            guard let value = Double(String(decoding: digits, as: UTF8.self)) else { return false }
            digits = []
            numbers.append(value)
            return true
        }
        func endCommand() -> Bool {
            guard endNumber() else { return false }
            switch (command, numbers.count) {
            case (nil, 0): break
            case (UInt8(ascii: "M"), 2): path.move(to: point(0))
            case (UInt8(ascii: "L"), 2): path.addLine(to: point(0))
            case (UInt8(ascii: "C"), 6): path.addCurve(to: point(4), control1: point(0), control2: point(2))
            case (UInt8(ascii: "Z"), 0): path.closeSubpath()
            default: return false
            }
            numbers = []
            return true
        }

        for byte in text.utf8 {
            switch byte {
            case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "."), UInt8(ascii: "-"): digits.append(byte)
            case UInt8(ascii: " "): guard endNumber() else { return nil }
            default:
                guard endCommand() else { return nil }
                command = byte
            }
        }
        return endCommand() && !path.isEmpty ? path : nil
    }
}

/// Gradients that some marks need, in fractions of the mark's box.
nonisolated enum BrandGradient: String, CaseIterable, Sendable {
    case codex, g0, g1, g2, a0, a1

    var gradient: LinearGradient {
        switch self {
        case .codex: Self.linear([("#B1A7FF", 0), ("#7A9DFF", 0.5), ("#3941FF", 1)], from: (0.5, 0), to: (0.5, 1))
        case .g0: Self.linear([("#08B962", 0), ("#08B96200", 1)], from: (0.29, 0.65), to: (0.46, 0.5))
        case .g1: Self.linear([("#F94543", 0), ("#F9454300", 1)], from: (0.33, 0.23), to: (0.48, 0.46))
        case .g2: Self.linear([("#FABC12", 0), ("#FABC1200", 0.46)], from: (0.15, 0.56), to: (0.73, 0.5))
        case .a0: Self.linear([("#F9574A", 0), ("#F7A63B", 0.18), ("#5CB96A", 0.45), ("#3186FF", 0.8)], from: (0.5, 0), to: (0.35, 1))
        case .a1: Self.linear([("#3186FF00", 0.45), ("#3186FF", 0.75)], from: (0.2, 0.35), to: (0.95, 0.65))
        }
    }

    private static func linear(
        _ stops: [(hex: String, location: Double)], from: (Double, Double), to: (Double, Double)
    ) -> LinearGradient {
        LinearGradient(
            stops: stops.map { Gradient.Stop(color: Color(hex: $0.hex) ?? .clear, location: $0.location) },
            startPoint: UnitPoint(x: from.0, y: from.1), endPoint: UnitPoint(x: to.0, y: to.1)
        )
    }
}

extension BrandArt {
    private static var parsed: [String: BrandArt] = [:]

    /// Marks are read the first time each one is drawn.
    static func named(_ name: String) -> BrandArt? {
        if let art = parsed[name] { return art }
        guard let art = sources[name].flatMap(BrandArt.init(source:)) else { return nil }
        parsed[name] = art
        return art
    }
}

/// A mark, fitted and centred in a square of the given side.
struct BrandLogo: View {
    let art: BrandArt
    let side: CGFloat

    var body: some View {
        let scale = side / max(art.size.width, art.size.height, 1)
        ZStack {
            ForEach(art.layers.indices, id: \.self) { index in
                let layer = art.layers[index]
                let shape = BrandLayerShape(path: layer.path, scale: scale)
                switch layer.fill {
                case .solid(let color): shape.fill(color.color, style: FillStyle(eoFill: layer.isEvenOdd))
                case .gradient(let gradient): shape.fill(gradient.gradient, style: FillStyle(eoFill: layer.isEvenOdd))
                }
            }
        }
        .frame(width: art.size.width * scale, height: art.size.height * scale)
        .frame(width: side, height: side)
    }
}

/// Fills the whole box of the mark, so gradients are measured against the mark and not against one layer.
private struct BrandLayerShape: Shape {
    let path: Path
    let scale: CGFloat

    nonisolated func path(in rect: CGRect) -> Path {
        path.applying(CGAffineTransform(scaleX: scale, y: scale))
    }
}
