import NocthlyCore
import SwiftUI

/// The living face. Takes the colour of `foregroundStyle` and the size of its frame.
public struct NocthlyFace: View {
    public enum Mood: String, CaseIterable, Sendable {
        case neutral
        /// Eyes wide open.
        case listening
        /// Eyes take turns squinting.
        case thinking
        /// The mouth moves.
        case speaking
        case error
        case sleeping
    }

    private struct Trigger: Equatable {
        var mood: Mood
        var isMoving: Bool
    }

    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var pose: FacePose
    private let mood: Mood
    private let isActive: Bool

    /// - Parameter isActive: pass false while the face cannot be seen; it then stays still and costs nothing.
    ///   A face that is not in the view tree never runs.
    public init(mood: Mood = .neutral, isActive: Bool = true) {
        self.mood = mood
        self.isActive = isActive
        _pose = State(initialValue: FaceChoreography.rest(for: mood))
    }

    public var body: some View {
        FaceShape(pose: pose)
            .aspectRatio(FaceShape.designSize.width / FaceShape.designSize.height, contentMode: .fit)
            .task(id: Trigger(mood: mood, isMoving: isActive && !reduceMotion)) { await perform() }
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isImage)
    }

    private func perform() async {
        withAnimation(reduceMotion ? NMotion.fade : .easeInOut(duration: 0.24)) {
            pose = FaceChoreography.rest(for: mood)
        }
        guard isActive, !reduceMotion else { return }
        var generator = SystemRandomNumberGenerator()
        while !Task.isCancelled {
            let beats = FaceChoreography.beats(for: mood, using: &generator)
            if beats.isEmpty { return }
            for beat in beats {
                do { try await Task.sleep(for: .seconds(beat.delay)) } catch { return }
                withAnimation(.easeInOut(duration: beat.duration)) { pose = beat.pose }
            }
        }
    }

    private var label: String {
        switch mood {
        case .neutral: "Nocthly"
        case .listening: L("Nocthly ouvindo", "Nocthly listening")
        case .thinking: L("Nocthly pensando", "Nocthly thinking")
        case .speaking: L("Nocthly falando", "Nocthly speaking")
        case .error: L("Nocthly com um erro", "Nocthly has an error")
        case .sleeping: L("Nocthly dormindo", "Nocthly sleeping")
        }
    }
}
