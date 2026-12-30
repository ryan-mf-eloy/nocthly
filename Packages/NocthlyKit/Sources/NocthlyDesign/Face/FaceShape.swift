import SwiftUI

/// The Nocthly face at rest, redrawn as vectors. Units are pixels of the reference logo, where it was measured.
public struct FaceView: View {
    /// 1 = eyes open, 0 = closed.
    public var eyeOpenness: CGFloat
    /// 1 = resting smile. Higher is deeper, 0 is flat, negative is a frown.
    public var smile: CGFloat

    public init(eyeOpenness: CGFloat = 1, smile: CGFloat = 1) {
        self.eyeOpenness = eyeOpenness
        self.smile = smile
    }

    public static let designSize = FaceShape.designSize

    public var body: some View {
        FaceShape(pose: FacePose(leftEye: eyeOpenness, rightEye: eyeOpenness, smile: smile))
            .aspectRatio(Self.designSize.width / Self.designSize.height, contentMode: .fit)
            .accessibilityHidden(true)
    }
}

/// Everything that can move in the face.
nonisolated struct FacePose: Hashable, Sendable {
    /// 1 = open, 0 = closed, above 1 = wide open.
    var leftEye: CGFloat = 1
    var rightEye: CGFloat = 1
    /// Sideways look, from -1 (left) to 1 (right).
    var gaze: CGFloat = 0
    var smile: CGFloat = 1
    /// 0 = closed mouth, 1 = wide open.
    var mouth: CGFloat = 0

    static let neutral = FacePose()
}

nonisolated struct FaceShape: Shape {
    var pose: FacePose

    static let designSize = CGSize(width: 72, height: 68)

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>> {
        get {
            AnimatablePair(
                AnimatablePair(pose.leftEye, pose.rightEye),
                AnimatablePair(pose.gaze, AnimatablePair(pose.smile, pose.mouth))
            )
        }
        set {
            pose.leftEye = newValue.first.first
            pose.rightEye = newValue.first.second
            pose.gaze = newValue.second.first
            pose.smile = newValue.second.second.first
            pose.mouth = newValue.second.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let look = pose.gaze * 2.4
        addEye(to: &path, center: CGPoint(x: 6.5 + look, y: 8.3), openness: pose.leftEye)
        addEye(to: &path, center: CGPoint(x: 65.5 + look, y: 8.3), openness: pose.rightEye)
        addNose(to: &path)
        addMouth(to: &path)

        let scale = min(rect.width / Self.designSize.width, rect.height / Self.designSize.height)
        return path.applying(
            CGAffineTransform(
                translationX: rect.midX - Self.designSize.width / 2 * scale,
                y: rect.midY - Self.designSize.height / 2 * scale
            ).scaledBy(x: scale, y: scale)
        )
    }

    private func addEye(to path: inout Path, center: CGPoint, openness: CGFloat) {
        let height = max(15.3 * openness, 4.4)
        let radius = min(4.6, height / 2)
        path.addRoundedRect(
            in: CGRect(x: center.x - 6, y: center.y - height / 2, width: 12, height: height),
            cornerSize: CGSize(width: radius, height: radius),
            style: .circular
        )
    }

    private func addNose(to path: inout Path) {
        var nose = Path()
        nose.move(to: CGPoint(x: 37.6, y: 5.4))
        nose.addLine(to: CGPoint(x: 37.6, y: 30.8))
        nose.addArc(tangent1End: CGPoint(x: 37.6, y: 36.5), tangent2End: CGPoint(x: 31.9, y: 36.5), radius: 5.7)
        nose.addLine(to: CGPoint(x: 28.8, y: 36.5))
        path.addPath(nose.strokedPath(StrokeStyle(lineWidth: 10.1, lineCap: .round, lineJoin: .round)))
    }

    private func addMouth(to path: inout Path) {
        let left = CGPoint(x: 13.6, y: 53.2)
        let right = CGPoint(x: 57.7, y: 53.2)
        let dip = 12.5 * pose.smile
        // Keeps the frown inside the design space.
        let lift = min(pose.smile, 0) * -6
        let open = 11 * max(pose.mouth, 0)
        let lip = StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round)

        func curve(_ mouth: inout Path, depth: CGFloat, reversed: Bool) {
            let controls = (CGPoint(x: 25.6, y: left.y + depth + lift), CGPoint(x: 45.7, y: left.y + depth + lift))
            mouth.addCurve(
                to: CGPoint(x: reversed ? left.x : right.x, y: left.y + lift),
                control1: reversed ? controls.1 : controls.0,
                control2: reversed ? controls.0 : controls.1
            )
        }

        var mouth = Path()
        mouth.move(to: CGPoint(x: left.x, y: left.y + lift))
        curve(&mouth, depth: dip - open * 0.4, reversed: false)
        if open > 0.01 {
            curve(&mouth, depth: dip + open, reversed: true)
            mouth.closeSubpath()
            path.addPath(mouth)
        }
        path.addPath(mouth.strokedPath(lip))
    }
}
