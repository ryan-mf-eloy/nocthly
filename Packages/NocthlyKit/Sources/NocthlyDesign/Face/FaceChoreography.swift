import Foundation

/// One movement of the face: wait, then go to a pose.
nonisolated struct FaceBeat: Hashable, Sendable {
    var delay: TimeInterval
    var pose: FacePose
    var duration: TimeInterval
}

/// What the face does in each mood. Pure, so the timing can be tested.
nonisolated enum FaceChoreography {
    /// The pose of a still face in this mood.
    static func rest(for mood: NocthlyFace.Mood) -> FacePose {
        switch mood {
        case .neutral: .neutral
        case .listening: FacePose(leftEye: 1.14, rightEye: 1.14, smile: 0.75)
        case .thinking: FacePose(leftEye: 0.45, rightEye: 1, gaze: 0.6, smile: 0.35)
        case .speaking: FacePose(smile: 1, mouth: 0.4)
        case .error: FacePose(leftEye: 0.6, rightEye: 0.6, smile: -0.75)
        case .sleeping: FacePose(leftEye: 0, rightEye: 0, smile: 0.55)
        }
    }

    /// The next few movements. Empty for moods that stay still.
    static func beats(for mood: NocthlyFace.Mood, using generator: inout some RandomNumberGenerator) -> [FaceBeat] {
        let rest = rest(for: mood)
        switch mood {
        case .neutral, .listening:
            let pause = TimeInterval.random(in: 2.4...6.4, using: &generator)
            var beats = blink(from: rest, after: pause)
            switch Int.random(in: 0..<6, using: &generator) {
            case 0:
                beats += blink(from: rest, after: 0.12)
            case 1:
                var glance = rest
                glance.gaze = Bool.random(using: &generator) ? 1 : -1
                beats += [
                    FaceBeat(delay: 0.7, pose: glance, duration: 0.22),
                    FaceBeat(delay: .random(in: 0.5...1.1, using: &generator), pose: rest, duration: 0.26),
                ]
            default:
                break
            }
            return beats
        case .thinking:
            var other = rest
            swap(&other.leftEye, &other.rightEye)
            other.gaze = -rest.gaze
            return [
                FaceBeat(delay: 0.5, pose: other, duration: 0.32),
                FaceBeat(delay: 0.5, pose: rest, duration: 0.32),
            ]
        case .speaking:
            var beats = (0..<Int.random(in: 8...14, using: &generator)).map { _ in
                var pose = rest
                pose.mouth = .random(in: 0.05...0.85, using: &generator)
                return FaceBeat(delay: .random(in: 0.09...0.17, using: &generator), pose: pose, duration: 0.12)
            }
            beats += blink(from: rest, after: 0.1)
            return beats
        case .error, .sleeping:
            return []
        }
    }

    private static func blink(from rest: FacePose, after delay: TimeInterval) -> [FaceBeat] {
        var closed = rest
        closed.leftEye = 0
        closed.rightEye = 0
        return [
            FaceBeat(delay: delay, pose: closed, duration: 0.07),
            FaceBeat(delay: 0.1, pose: rest, duration: 0.13),
        ]
    }
}
