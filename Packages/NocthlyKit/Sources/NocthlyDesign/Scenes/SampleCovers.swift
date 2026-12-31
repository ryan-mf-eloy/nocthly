import ImageIO
import SwiftUI

/// Covers for the scenes, drawn here. They are of nobody.
public enum SampleCovers {
    /// A moon over hills, for a song.
    public static let night = picture(NightCover(), CGSize(width: 320, height: 320))
    /// A sun between two sails, for a second song.
    public static let sun = picture(SunCover(), CGSize(width: 320, height: 320))
    /// Without any colour.
    public static let grey = picture(GreyCover(), CGSize(width: 320, height: 320))
    /// Two voices, for a podcast.
    public static let voices = picture(VoicesCover(), CGSize(width: 320, height: 320))
    /// The frame of a video.
    public static let film = picture(FilmFrame(), CGSize(width: 480, height: 270))
    /// The frame of a video made on a phone.
    public static let tall = picture(SunCover(), CGSize(width: 270, height: 480))
    /// Somewhere far away, live.
    public static let harbour = picture(HarbourFrame(), CGSize(width: 480, height: 270))

    private static func picture(_ view: some View, _ size: CGSize) -> Data? {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height).clipped())
        renderer.scale = 2
        let data = NSMutableData()
        guard let image = renderer.cgImage, let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

/// A line of hills from one side to the other, in fractions of the frame.
private nonisolated struct Hills: Shape {
    var left: CGFloat
    var middle: CGFloat
    var right: CGFloat

    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y) }
        return Path { path in
            path.move(to: point(0, left))
            path.addCurve(to: point(0.55, middle), control1: point(0.2, left - 0.12), control2: point(0.38, middle - 0.1))
            path.addCurve(to: point(1, right), control1: point(0.72, middle + 0.1), control2: point(0.86, right + 0.06))
            path.addLine(to: point(1, 1))
            path.addLine(to: point(0, 1))
            path.closeSubpath()
        }
    }
}

private func shade(_ hex: String) -> Color { (NColorValue(hex: hex) ?? NTheme.Palette.accent).color }

private struct NightCover: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [shade("#1B1547"), shade("#5B2F8F"), shade("#D9617B")], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.85))
            Circle().fill(shade("#FFD9A0")).frame(width: 118, height: 118).offset(x: 58, y: -18)
            Hills(left: 0.68, middle: 0.74, right: 0.6).fill(shade("#2B1152"))
            Hills(left: 0.84, middle: 0.8, right: 0.88).fill(shade("#150A2B"))
        }
    }
}

private struct SunCover: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [shade("#F7B267"), shade("#F25C54")], startPoint: .top, endPoint: .bottom)
            Circle().fill(shade("#FFE8C2")).frame(width: 150, height: 150)
            Circle().fill(shade("#0E6E78")).frame(width: 300, height: 300).offset(x: -118, y: 168)
            Circle().fill(shade("#0A4B5C")).frame(width: 260, height: 260).offset(x: 124, y: 176)
        }
    }
}

private struct GreyCover: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [shade("#D8D8D8"), shade("#6E6E6E")], startPoint: .topLeading, endPoint: .bottomTrailing)
            ForEach(0..<5, id: \.self) { index in
                Circle().stroke(shade("#1C1C1C").opacity(0.8 - Double(index) * 0.13), lineWidth: 9)
                    .frame(width: 60 + CGFloat(index) * 62, height: 60 + CGFloat(index) * 62)
                    .offset(x: -36, y: 40)
            }
        }
    }
}

private struct VoicesCover: View {
    var body: some View {
        ZStack {
            shade("#F2C14E")
            UnevenRoundedRectangle(topLeadingRadius: 90, bottomTrailingRadius: 90).fill(shade("#1F6F50"))
                .frame(width: 176, height: 176).offset(x: -44, y: -40)
            UnevenRoundedRectangle(topLeadingRadius: 90, bottomTrailingRadius: 90).fill(shade("#E4572E").opacity(0.92))
                .frame(width: 176, height: 176).offset(x: 44, y: 44)
        }
    }
}

private struct FilmFrame: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [shade("#0F3D4A"), shade("#0B2530")], startPoint: .top, endPoint: .bottom)
            Circle().fill(shade("#58D6B4")).frame(width: 128, height: 128).offset(x: 16, y: 26)
            Rectangle().fill(shade("#1F7A5C")).frame(width: 190, height: 190).rotationEffect(.degrees(42)).offset(x: -98, y: 138)
            UnevenRoundedRectangle(bottomLeadingRadius: 20, bottomTrailingRadius: 20).fill(shade("#05141A"))
                .frame(width: 190, height: 38).offset(y: -116)
        }
    }
}

private struct HarbourFrame: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [shade("#20315E"), shade("#C96A8B"), shade("#F6B38A")], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.62))
            Rectangle().fill(shade("#182449")).frame(height: 104).offset(y: 84)
            ForEach(0..<6, id: \.self) { index in
                Rectangle().fill(shade("#F6B38A").opacity(0.5 - Double(index) * 0.07))
                    .frame(width: 128 - CGFloat(index) * 14, height: 3).offset(x: 70, y: 44 + CGFloat(index) * 13)
            }
            Circle().fill(shade("#FFE3C4")).frame(width: 58, height: 58).offset(x: 70, y: 4)
            Rectangle().fill(shade("#182449")).frame(height: 40).offset(y: 52).mask { Hills(left: 0.3, middle: 0.75, right: 0.95) }
        }
    }
}
