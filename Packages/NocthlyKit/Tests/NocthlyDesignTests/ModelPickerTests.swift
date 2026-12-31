import NocthlyCore
@testable import NocthlyDesign
import Testing

@Suite struct ModelPickerTests {
    private func provider(_ id: BackendID, _ isReady: Bool = true) -> NModelProvider {
        NModelProvider(id: id, name: id.displayName, isReady: isReady)
    }

    @Test func theTwoWaysToACompanyAreOneWithTheSubscriptionFirst() {
        let makers = ModelMaker.makers(of: [provider(.anthropicAPI), provider(.claudeCLI), provider(.codexCLI), provider(.openAIAPI)])
        #expect(makers.map(\.id) == [.anthropic, .openAI])
        #expect(makers[0].ways.map(\.id) == [.claudeCLI, .anthropicAPI])
        #expect(makers[1].ways.map(\.id) == [.codexCLI, .openAIAPI])
        #expect(makers[0].has(.anthropicAPI) && !makers[0].has(.openAIAPI) && !makers[0].has(nil))
    }

    /// In the middle of it, the soft edge of the list left a smudge where the name was.
    @Test func aListWithoutRoomEndsBelowTheNameInARow() {
        let list = CutInARow(row: 36, content: 180, limit: 170)
        #expect(list.height(in: nil) == 168)
        #expect(list.height(in: 80) == 60)
        #expect(list.height(in: list.height(in: 80)) == 60)
        #expect(list.height(in: 0) == 36)
        #expect(CutInARow(row: 36, content: 108, limit: 170).height(in: 120) == 108)
        #expect(CutInARow(row: 36, content: 0, limit: 170).height(in: 120) == 36)
    }

    @Test func companiesThatAnswerNowComeFirst() {
        let makers = ModelMaker.makers(of: [provider(.claudeCLI, false), provider(.geminiAPI), provider(.codexCLI, false), provider(.appleOnDevice)])
        #expect(makers.map(\.id) == [.google, .apple, .anthropic, .openAI])
        #expect(makers.map(\.isReady) == [true, true, false, false])
    }

    @Test func oneReadyWayIsEnoughForACompany() {
        let maker = ModelMaker.makers(of: [provider(.claudeCLI, false), provider(.anthropicAPI)])[0]
        #expect(maker.isReady)
        #expect(maker.readyWays.map(\.id) == [.anthropicAPI])
        // Whoever has neither is led to the subscription.
        #expect(ModelMaker.makers(of: [provider(.openAIAPI, false), provider(.codexCLI, false)])[0].ways.first?.id == .codexCLI)
    }

    @Test func theWayInUseStaysInSightWhenItStopsAnswering() {
        let maker = ModelMaker.makers(of: [provider(.claudeCLI, false), provider(.anthropicAPI)])[0]
        #expect(maker.openWays(using: .claudeCLI).map(\.id) == [.claudeCLI, .anthropicAPI])
        #expect(maker.openWays(using: .anthropicAPI).map(\.id) == [.anthropicAPI])
        #expect(maker.openWays(using: nil).map(\.id) == [.anthropicAPI])
    }

    @Test func theNameBesideAMarkDoesNotRepeatTheMaker() {
        func info(_ backend: BackendID, _ id: String, _ name: String, _ detail: String? = nil) -> ModelInfo {
            ModelInfo(ref: ModelRef(backend: backend, model: id), name: name, detail: detail)
        }
        #expect(info(.anthropicAPI, "claude-opus-5-6", "Claude Opus 5.6").shortName == "Opus 5.6")
        #expect(info(.openAIAPI, "gpt-6.3-astra", "GPT-6.3 Astra").shortName == "GPT-6.3 Astra")
        // The default of an account says what it is.
        #expect(info(.claudeCLI, "", "Padrão da sua conta", "Claude Opus 5.6").shortName == "Opus 5.6")
        // Before the service answers, the id is all there is.
        let unnamed = [
            (BackendID.anthropicAPI, "claude-opus-5-6", "Opus 5.6"), (.anthropicAPI, "claude-haiku-4-5-20251001", "Haiku 4.5"), (.claudeCLI, "opus", "Opus"),
            (.openAIAPI, "gpt-6.3-astra", "GPT-6.3 Astra"), (.geminiAPI, "gemini-3.8-flash", "Gemini 3.8 Flash"),
        ]
        for (backend, id, name) in unnamed { #expect(info(backend, id, id).shortName == name) }
        #expect(info(.appleOnDevice, "", "Modelo da Apple", "roda neste Mac").shortName == "Modelo da Apple")
    }
}
