import SwiftUI

/// The Nocthly face, redrawn as vectors in a 60 × 66 design space measured from the reference logo.
public struct FaceView: View {
    /// 1 = eyes open, 0 = closed.
    public var eyeOpenness: CGFloat
    /// 1 = resting smile. Higher is wider, 0 is flat.
    public var smile: CGFloat

    public init(eyeOpenness: CGFloat = 1, smile: CGFloat = 1) {
        self.eyeOpenness = eyeOpenness
        self.smile = smile
    }

    public static let designSize = CGSize(width: 60, height: 66)

    public var body: some View {
        FaceShape(eyeOpenness: eyeOpenness, smile: smile)
            .aspectRatio(Self.designSize.width / Self.designSize.height, contentMode: .fit)
            .accessibilityHidden(true)
    }
}

struct FaceShape: Shape {
    var eyeOpenness: CGFloat
    var smile: CGFloat

    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(eyeOpenness, smile) }
        set {
            eyeOpenness = newValue.first
            smile = newValue.second
        }
    }

    nonisolated func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / 60, rect.height / 66)
        var path = Path()

        let eyeHeight = max(15 * eyeOpenness, 2.4)
        for x in [CGFloat(0.5), 48.5] {
            path.addRoundedRect(
                in: CGRect(x: x, y: 7.5 - eyeHeight / 2, width: 11, height: eyeHeight),
                cornerSize: CGSize(width: min(3.6, eyeHeight / 2), height: min(3.6, eyeHeight / 2)),
                style: .continuous
            )
        }

        var nose = Path()
        nose.move(to: CGPoint(x: 28.5, y: 4.6))
        nose.addLine(to: CGPoint(x: 28.5, y: 29))
        nose.addQuadCurve(to: CGPoint(x: 22.5, y: 35), control: CGPoint(x: 28.5, y: 35))
        nose.addLine(to: CGPoint(x: 19.5, y: 35))
        path.addPath(nose.strokedPath(StrokeStyle(lineWidth: 9.2, lineCap: .round, lineJoin: .round)))

        var mouth = Path()
        mouth.move(to: CGPoint(x: 6.5, y: 51.5))
        mouth.addCurve(
            to: CGPoint(x: 53.5, y: 51.5),
            control1: CGPoint(x: 19, y: 51.5 + 12.5 * smile),
            control2: CGPoint(x: 41, y: 51.5 + 12.5 * smile)
        )
        path.addPath(mouth.strokedPath(StrokeStyle(lineWidth: 7.8, lineCap: .round)))

        return path.applying(
            CGAffineTransform(
                translationX: rect.midX - 30 * scale, y: rect.midY - 33 * scale
            ).scaledBy(x: scale, y: scale)
        )
    }
}
