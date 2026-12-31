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

    /// One of each name in the catalog.
    private static let geminis = [
        "gemini-4-carbon", "gemini-4-neon", "gemini-helium", "gemini-4-hydrogen", "gemini-3.8-flash", "gemini-3.5-flash-lite", "gemini-3.1-pro-preview",
    ]

    @Test func everyLineOfModelsHasItsOwnDrawing() {
        func effect(_ backend: BackendID, _ id: String) -> EffortEffect { EffortEffect(ModelRef(backend: backend, model: id)) }
        let all = ["claude-fable-5-2", "claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5"].map { effect(.anthropicAPI, $0) }
            + ["gpt-6.3-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6-luna"].map { effect(.openAIAPI, $0) }
            + Self.geminis.map { effect(.geminiAPI, $0) }
        #expect(Set(all).count == all.count)
        #expect(Set(all.map(\.pattern)) == Set(EffortEffect.Pattern.allCases))
        // The program and the service draw the same thing for the same model, also under the short names of the program.
        #expect(effect(.claudeCLI, "opus") == effect(.anthropicAPI, "claude-opus-5-6"))
        #expect(effect(.antigravityCLI, "gemini-3.6-flash") == effect(.geminiAPI, "gemini-3.8-flash"))
        // The account's own choice, and a name of tomorrow.
        #expect(effect(.antigravityCLI, "").pattern == .aurora && effect(.geminiAPI, "gemini-5-xenon").pattern == .aurora)
        #expect(effect(.codexCLI, "gpt-6.2-sol") == effect(.openAIAPI, "gpt-6.2-sol"))
        // Other makers can be behind one program.
        #expect(effect(.antigravityCLI, "claude-sonnet-5-6").pattern == .mosaic)
        #expect(effect(.anthropicAPI, "something-new").pattern == .mosaic)
    }

    @Test func theDrawingStaysWithinItsRangeAndMoves() {
        for pattern in [EffortEffect.Pattern.ripple, .rays, .hills, .moon] {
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
        for id in ["claude-opus-5-6", "gpt-6-luna", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6.3-astra"] {
            let effect = EffortEffect(ModelRef(backend: .openAIAPI, model: id))
            let moments = [4.0, 4.0625, 5, 60].map { effect.trace(in: size, at: $0) }
            #expect(moments[0] != moments[1] && moments[0] != moments[2], "\(id)")
            #expect(moments.allSatisfy { !$0.isEmpty && $0.count < 350 }, "\(id)")
            #expect(moments.joined().allSatisfy { $0.color.opacity <= 0.45 }, "\(id)")
            #expect(effect.trace(in: .zero, at: 4).isEmpty)
            #expect(effect.lights(in: size, at: 4).isEmpty)
        }
    }

    // MARK: Particles

    private static let band = CGSize(width: 292, height: 42), chip = CGSize(width: 170, height: 28)

    @Test(arguments: geminis) func theParticlesAreAFunctionOfTheTime(_ id: String) {
        let effect = EffortEffect(ModelRef(backend: .geminiAPI, model: id))
        for (size, isSmall) in [(Self.band, false), (Self.chip, true)] {
            func lights(_ time: TimeInterval) -> [EffortLight] { effect.lights(in: size, at: time, isSmall: isSmall) }
            #expect(lights(4) == lights(4))
            #expect(lights(4) != lights(4.0625))
            for time in [0, 0.35, 1, 4, 61.7, 86_400] {
                let lights = lights(time)
                #expect(!lights.isEmpty && lights.count < 700)
                #expect(lights.allSatisfy { (0...1).contains($0.color.opacity) && $0.radius >= 0 && $0.place.x.isFinite && $0.place.y.isFinite })
            }
        }
        #expect(effect.lights(in: .zero, at: 4).isEmpty && effect.trace(in: Self.chip, at: 4).isEmpty)
    }

    /// White on the ground of every one, with nothing bright where the name of the level is.
    @Test(arguments: geminis) func theNameOfTheLevelIsReadable(_ id: String) {
        let effect = EffortEffect(ModelRef(backend: .geminiAPI, model: id))
        #expect(effect.colors.prefix(2).allSatisfy { NColorValue(white: 1).contrast(on: $0) > 7 })
        for time in stride(from: 0.0, to: 12, by: 0.7) {
            let left = effect.lights(in: Self.band, at: time).filter { light in
                // These come out of nothing.
                if case .curve = light.shape { return false }
                if case .tail(let end, _) = light.shape { return end.x < Self.band.width * 0.3 }
                return light.place.x + light.radius < Self.band.width * 0.3
            }
            #expect(left.allSatisfy { $0.color.opacity < 0.1 })
        }
    }

    /// Nothing jumps: what starts over does it out of sight. Total light, from one frame to the next.
    @Test(arguments: geminis) func nothingPopsInOrOut(_ id: String) {
        let effect = EffortEffect(ModelRef(backend: .geminiAPI, model: id)), area = CGRect(origin: .zero, size: Self.band)
        func light(_ time: TimeInterval) -> Double {
            effect.lights(in: Self.band, at: time).filter { area.contains($0.place) }.map(\.color.opacity).reduce(0, +)
        }
        let frames = stride(from: 2.0, to: 8, by: 1 / 30).map(light), average = frames.reduce(0, +) / Double(frames.count)
        #expect(zip(frames, frames.dropFirst()).allSatisfy { abs($0 - $1) < average * 0.2 })
    }
}
