import CoreGraphics
import Foundation
import NocthlyCore
@testable import NocthlyDesign
import Testing

@Suite struct EffortTests {
    private func model(_ id: String, _ efforts: [ReasoningEffort], by backend: BackendID = .openAIAPI, usual: ReasoningEffort? = nil) -> ModelInfo {
        ModelInfo(ref: ModelRef(backend: backend, model: id), name: id, efforts: efforts, defaultEffort: usual)
    }

    @Test func theMaximumIsTheLastLevelOfEachModel() {
        let long = model("a", [.low, .medium, .high, .xhigh, .max]), short = model("b", [.low, .medium, .high])
        #expect(long.isMaximum(.max) && !long.isMaximum(.high))
        #expect(short.isMaximum(.high))
        // With nothing to choose, nothing is a maximum.
        #expect(!model("c", [.high]).isMaximum(.high))
    }

    @Test func aChoiceOfAnotherModelIsShownWhereThisOneGoes() {
        let short = model("b", [.low, .medium, .high], usual: .medium)
        #expect(short.shownEffort(.max) == .high)
        #expect(short.shownEffort(nil) == .medium)
        #expect(model("c", [.low, .high]).shownEffort(nil) == .low)
    }

    @Test func everyLineOfModelsHasItsOwnDrawing() {
        func effect(_ backend: BackendID, _ id: String) -> EffortEffect { EffortEffect(ModelRef(backend: backend, model: id)) }
        let all = ["claude-fable-5-2", "claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5"].map { effect(.anthropicAPI, $0) }
            + ["gpt-6.3-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6-luna"].map { effect(.openAIAPI, $0) }
            + ["gemini-carbon", "gemini-neon", "gemini-helium"].map { effect(.geminiAPI, $0) }
        #expect(Set(all).count == all.count)
        #expect(Set(all.map(\.pattern)) == Set(EffortEffect.Pattern.allCases))
        // The program and the service draw the same thing for the same model, also under the short names of the program.
        #expect(effect(.claudeCLI, "opus") == effect(.anthropicAPI, "claude-opus-5-6"))
        #expect(effect(.codexCLI, "gpt-6.2-sol") == effect(.openAIAPI, "gpt-6.2-sol"))
        // Other makers can be behind one program.
        #expect(effect(.antigravityCLI, "claude-sonnet-5-6").pattern == .mosaic)
        #expect(effect(.anthropicAPI, "something-new").pattern == .mosaic)
    }

    @Test func theDrawingStaysWithinItsRangeAndMoves() {
        for pattern in EffortEffect.Pattern.allCases where pattern != .mosaic && pattern != .glow {
            var points: [(Double, CGPoint)] = []
            for column in 0..<60 {
                for row in -4...4 { points.append((Double(column) / 60, CGPoint(x: Double(column * 5 - 255), y: Double(row * 5)))) }
            }
            func lights(_ time: TimeInterval) -> [Double] { points.map { EffortEffect.light(pattern, x: $0.0, point: $0.1, time: time) } }
            #expect(lights(1).allSatisfy { (0...1).contains($0) }, "\(pattern)")
            #expect(lights(1) != lights(2.3), "\(pattern)")
        }
    }

    /// The one of the chip, which stays under the name of the model and of the level.
    @Test func theSmallDrawingMovesAndStaysQuiet() {
        let size = CGSize(width: 170, height: 28)
        for id in ["claude-opus-5-6", "gpt-6-luna", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6.3-astra", "gemini-neon"] {
            let effect = EffortEffect(ModelRef(backend: .openAIAPI, model: id))
            let moments = [4.0, 4.0625, 5, 60].map { effect.trace(in: size, at: $0) }
            #expect(moments[0] != moments[1] && moments[0] != moments[2], "\(id)")
            #expect(moments.allSatisfy { !$0.isEmpty && $0.count < 350 }, "\(id)")
            // The glow is one soft light, and the others are made of small ones.
            let limit = effect.pattern == .glow ? 0.7 : 0.45
            #expect(moments.joined().allSatisfy { $0.color.opacity <= limit }, "\(id)")
            #expect(effect.trace(in: .zero, at: 4).isEmpty)
        }
    }
}
