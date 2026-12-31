import NocthlyCore
import SwiftUI

/// Made-up apps to be captured. They only have to look like what people capture every day.
private struct SampleWindow<Content: View>: View {
    let title: String
    let isDark: Bool
    private let content: Content
    private let lights = [Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.78, blue: 0.25)]

    init(title: String, isDark: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.isDark = isDark
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                ForEach(lights, id: \.self) { Circle().fill($0).frame(width: 11, height: 11) }
                Text(title).font(.system(size: 12, weight: .semibold)).frame(maxWidth: .infinity)
                Color.clear.frame(width: 47, height: 1)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(isDark ? Color(white: 0.17) : Color(white: 0.94))
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(isDark ? .white : Color(white: 0.13))
        .background(isDark ? Color(white: 0.11) : .white)
    }
}

struct SampleInvoice: View {
    private var lines: [(String, String)] {
        [
            (L("Identidade visual", "Brand identity"), L("4.200", "4,200")), (L("Site, 6 páginas", "Website, 6 pages"), L("7.800", "7,800")),
            (L("Fotografia de produto", "Product photography"), L("2.150", "2,150")),
        ]
    }

    var body: some View {
        SampleWindow(title: L("Fatura 2041", "Invoice 2041")) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L("Fatura 2041", "Invoice 2041")).font(.system(size: 27, weight: .bold))
                        Text(L("Vence em 15 de junho", "Due on June 15")).font(.system(size: 14)).opacity(0.55)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 5) {
                        Text(L("Estúdio Aurora", "Aurora Studio")).font(.system(size: 14, weight: .semibold))
                        Text(verbatim: "marina@aurora.example").font(.system(size: 14)).opacity(0.55)
                    }
                }
                .padding(.bottom, 34)
                ForEach(lines, id: \.0) { line in
                    HStack {
                        Text(line.0)
                        Spacer()
                        Text(line.1).monospacedDigit()
                    }
                    .font(.system(size: 16))
                    .frame(height: 46)
                    .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.09)).frame(height: 1) }
                }
                HStack {
                    Text(L("Total", "Total"))
                    Spacer()
                    Text(verbatim: L("14.150", "14,150")).monospacedDigit()
                }
                .font(.system(size: 21, weight: .bold))
                .padding(.top, 24)
                Spacer(minLength: 0)
            }
            .padding(36)
        }
    }
}

struct SampleChat: View {
    var body: some View {
        SampleWindow(title: "Marina") {
            VStack(spacing: 12) {
                bubble(L("Oi! Já fechou os valores do site?", "Hi! Are the website prices final?"), isMine: false)
                bubble(L("Fechei agora há pouco.", "Yes, just now."), isMine: true)
                bubble(L("Pode mandar a fatura hoje?", "Can you send the invoice today?"), isMine: false)
                bubble(L("Mando até as três.", "By three o'clock."), isMine: true)
                Spacer(minLength: 0)
            }
            .padding(26)
        }
    }

    private func bubble(_ text: String, isMine: Bool) -> some View {
        Text(text)
            .font(.system(size: 17))
            .foregroundStyle(isMine ? .white : .black)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                isMine ? Color(red: 0.1, green: 0.5, blue: 1) : Color(white: 0.91), in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
    }
}

struct SampleCode: View {
    private static let lines = [
        "struct Invoice {", "    var lines: [Line]", "", "    func total(of lines: [Line]) -> Decimal {", "        lines.reduce(0) { sum, line in",
        "            sum + line.price * line.count", "        }", "    }", "}",
    ]

    var body: some View {
        SampleWindow(title: "Invoice.swift", isDark: true) {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(Self.lines.enumerated()), id: \.offset) { index, line in
                    HStack(spacing: 20) {
                        Text("\(index + 1)").foregroundStyle(.white.opacity(0.28)).frame(width: 24, alignment: .trailing)
                        Text(line).foregroundStyle(color(of: line))
                    }
                    .font(.system(size: 17, design: .monospaced))
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
    }

    private func color(of line: String) -> Color {
        if line.contains("func") || line.contains("struct") { return Color(red: 1, green: 0.48, blue: 0.7) }
        return line.contains("var") ? Color(red: 0.55, green: 0.8, blue: 1) : .white.opacity(0.86)
    }
}

/// - `progress`: how much of the chart was drawn, so that the frames of a video differ.
struct SampleDashboard: View {
    let progress: Double
    private static let values: [Double] = [0.2, 0.34, 0.28, 0.45, 0.42, 0.6, 0.55, 0.74, 0.7, 0.92]

    var body: some View {
        SampleWindow(title: L("Painel", "Dashboard"), isDark: true) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    card(L("Receita", "Revenue"), L("48,2k", "48.2k"))
                    card(L("Clientes", "Customers"), L("1.204", "1,204"))
                    card(L("Retorno", "Return"), "68%")
                }
                chart
            }
            .padding(22)
        }
    }

    private func card(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 13)).opacity(0.6)
            Text(value).font(.system(size: 28, weight: .semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var chart: some View {
        GeometryReader { geometry in
            let step = geometry.size.width / CGFloat(Self.values.count - 1)
            Path { path in
                for (index, value) in Self.values.enumerated() {
                    let point = CGPoint(x: CGFloat(index) * step, y: geometry.size.height * (1 - value))
                    if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
            }
            .trim(from: 0, to: progress)
            .stroke(Color(red: 0.45, green: 0.85, blue: 0.7), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
        }
        .padding(20)
        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct SampleLandscape: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.99, green: 0.76, blue: 0.55), Color(red: 0.93, green: 0.5, blue: 0.5), Color(red: 0.4, green: 0.3, blue: 0.55)],
                startPoint: .top, endPoint: .bottom
            )
            Circle().fill(Color(red: 1, green: 0.93, blue: 0.75)).frame(width: 90, height: 90).offset(x: 130, y: -60)
            SampleRidge(heights: [0.55, 0.38, 0.62, 0.42, 0.58, 0.5]).fill(Color(red: 0.42, green: 0.28, blue: 0.48))
            SampleRidge(heights: [0.72, 0.8, 0.6, 0.76, 0.66, 0.84]).fill(Color(red: 0.2, green: 0.15, blue: 0.3))
        }
    }
}

/// A line of mountains, from the top of each peak as a fraction of the height.
private nonisolated struct SampleRidge: Shape {
    let heights: [CGFloat]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for (index, height) in heights.enumerated() {
            path.addLine(to: CGPoint(x: rect.width * CGFloat(index) / CGFloat(heights.count - 1), y: rect.height * height))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

struct SampleSlide: View {
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                Text(L("Plano do\ntrimestre", "Quarter\nplan")).font(.system(size: 52, weight: .bold))
                Text(L("Três entregas, uma por mês", "Three launches, one a month")).font(.system(size: 19)).opacity(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 54)
            ZStack {
                Circle().fill(Color(red: 1, green: 0.78, blue: 0.3)).frame(width: 230, height: 230)
                Circle().fill(Color(red: 0.95, green: 0.42, blue: 0.3)).frame(width: 130, height: 130).offset(x: -80, y: 80)
            }
            .frame(width: 320)
        }
        .foregroundStyle(.white)
        .frame(maxHeight: .infinity)
        .background(Color(red: 0.11, green: 0.24, blue: 0.4))
    }
}

/// Two windows over a wallpaper.
struct SampleDesktop: View {
    static let front = CGRect(x: 330, y: 100, width: 560, height: 390)
    static let back = CGRect(x: 90, y: 70, width: 400, height: 300)

    var body: some View {
        ZStack(alignment: .topLeading) {
            SampleLandscape()
            window(SampleChat(), at: Self.back)
            window(SampleInvoice(), at: Self.front)
        }
    }

    private func window(_ content: some View, at frame: CGRect) -> some View {
        content
            .frame(width: frame.width, height: frame.height)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
            .offset(x: frame.minX, y: frame.minY)
    }
}
