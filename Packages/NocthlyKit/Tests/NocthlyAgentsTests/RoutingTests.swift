import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAgents

@Suite struct ModelRouterTests {
    private func router(_ backends: [ScriptedBackend], _ change: (inout AppSettings) -> Void = { _ in }) -> ModelRouter {
        ModelRouter(backends: backends, settings: SettingsBox(change).reader)
    }

    @Test func withoutAChoiceTheSubscriptionAnswersThenTheKeyThenTheMac() async throws {
        let local = ScriptedBackend(.appleOnDevice), noKey = ScriptedBackend(.anthropicAPI, state: .needsKey)
        let key = ScriptedBackend(.geminiAPI), subscription = ScriptedBackend(.claudeCLI)
        #expect(try await router([local, noKey, key, subscription]).choose(for: .assistant).model == ModelRef(backend: .claudeCLI, model: ""))
        #expect(try await router([local, noKey, key]).choose(for: .summary).model == ModelRef(backend: .geminiAPI, model: "gemini-helium"))
        #expect(try await router([local, noKey]).choose(for: .assistant).model.backend == .appleOnDevice)
    }

    @Test func smallTasksDoNotStartAProgramWhenThereIsAKey() async throws {
        let both = [ScriptedBackend(.claudeCLI), ScriptedBackend(.geminiAPI)]
        #expect(try await router(both).choose(for: .quick).model.backend == .geminiAPI)
        #expect(try await router([both[0]]).choose(for: .quick).model.backend == .claudeCLI)
    }

    @Test func aChoiceIsNeverReplacedByAnotherProvider() async throws {
        let backends = [ScriptedBackend(.anthropicAPI), ScriptedBackend(.openAIAPI, state: .needsKey), ScriptedBackend(.codexCLI, state: .needsLogin(command: "codex login"))]
        await #expect(throws: AgentError.missingKey(.openAIAPI)) {
            try await router(backends) { $0.ai.models[.assistant] = ModelRef(backend: .openAIAPI, model: "gpt-6-luna") }.choose(for: .summary)
        }
        do {
            _ = try await router(backends).choose(for: .assistant, override: ModelRef(backend: .codexCLI, model: ""))
            Issue.record("Expected an error")
        } catch AgentError.unavailable(let message) {
            #expect(message.contains("codex login"))
        }
    }

    @Test func purposesFallBackToTheAssistantsModel() async throws {
        let backends = [ScriptedBackend(.anthropicAPI), ScriptedBackend(.openAIAPI)]
        let router = router(backends) {
            $0.ai.models = [.assistant: ModelRef(backend: .openAIAPI, model: "gpt-6.2-sol"), .summary: ModelRef(backend: .anthropicAPI, model: "")]
        }
        #expect(try await router.choose(for: .meetingAnswer).model.model == "gpt-6.2-sol")
        #expect(try await router.choose(for: .summary).model.model == "claude-opus-5-6")
        #expect(try await router.choose(for: .assistant, override: ModelRef(backend: .anthropicAPI, model: "claude-haiku-5-5")).model.model == "claude-haiku-5-5")
    }

    @Test func quickPrefersTheOnDeviceModelForText() async throws {
        let both = router([ScriptedBackend(.anthropicAPI), ScriptedBackend(.appleOnDevice)])
        #expect(try await both.choose(for: .quick).model.backend == .appleOnDevice)
        #expect(try await both.choose(for: .quick, needsImages: true).model == ModelRef(backend: .anthropicAPI, model: "claude-haiku-5-5"))
        #expect(try await both.choose(for: .quick, length: 50_000).model.backend == .anthropicAPI)
        #expect(try await router([ScriptedBackend(.appleOnDevice)]).choose(for: .quick, length: 50_000).model.backend == .appleOnDevice)
        #expect(try await router([ScriptedBackend(.openAIAPI)]).choose(for: .quick).model.model == "gpt-6-luna")
        for (backends, isAboutImages) in [([ScriptedBackend(.appleOnDevice)], true), ([], false)] {
            do {
                _ = try await router(backends).choose(for: .assistant, needsImages: true)
                Issue.record("Expected an error")
            } catch AgentError.unavailable(let message) {
                #expect(message.contains(L("imagem", "image")) == isAboutImages)
            }
        }
    }

    @Test func theLevelIsTheOneOfTheModelInUse() async throws {
        let opus = ModelRef(backend: .anthropicAPI, model: "claude-opus-5-6"), agent = ModelRef(backend: .claudeCLI, model: "")
        let router = router([ScriptedBackend(.anthropicAPI), ScriptedBackend(.claudeCLI)]) {
            $0.ai.efforts = [opus: .max, agent: .low]
            $0.ai.models = [.assistant: opus, .meetingAnswer: agent]
        }
        #expect(try await router.choose(for: .assistant).effort == .max)
        #expect(try await router.choose(for: .meetingAnswer).effort == .low)
        #expect(try await router.choose(for: .summary, override: ModelRef(backend: .anthropicAPI, model: "")).effort == .max)
        #expect(try await router.choose(for: .assistant, override: ModelRef(backend: .anthropicAPI, model: "claude-sonnet-5-6")).effort == nil)
        // Small tasks do not use it, even on the same model.
        #expect(try await router.choose(for: .quick, override: opus).effort == nil)
        #expect(await router.chooseForTitle(after: try router.choose(for: .assistant))?.effort == nil)
    }

    @Test func titlesStayWithTheProviderThatAnswered() async throws {
        let backends = [ScriptedBackend(.anthropicAPI), ScriptedBackend(.geminiAPI), ScriptedBackend(.claudeCLI)]
        let router = router(backends)
        let gemini = try await router.choose(for: .assistant, override: ModelRef(backend: .geminiAPI, model: "gemini-4-carbon"))
        #expect(await router.chooseForTitle(after: gemini)?.model == ModelRef(backend: .geminiAPI, model: "gemini-3.5-flash-lite"))
        let cli = try await router.choose(for: .assistant, override: ModelRef(backend: .claudeCLI, model: ""))
        #expect(await router.chooseForTitle(after: cli) == nil)
    }

    @Test func remembersThatACommandLineAgentIsReady() async throws {
        let ready = ScriptedBackend(.claudeCLI), missing = ScriptedBackend(.codexCLI, state: .needsLogin(command: "x"))
        let router = router([ready, missing])
        for _ in 0..<3 {
            _ = try await router.choose(for: .assistant)
            _ = try? await router.choose(for: .assistant, override: ModelRef(backend: .codexCLI, model: ""))
        }
        #expect(ready.availabilityChecks == 1)
        #expect(missing.availabilityChecks == 3)
    }
}

@Suite struct TextGeneratorTests {
    private func generator(_ backend: ScriptedBackend, slept: MutexBox<[Duration]> = MutexBox([])) -> TextGenerator {
        TextGenerator(router: ModelRouter(backends: [backend], settings: SettingsBox().reader), retry: RetryPolicy { wait in slept.withLock { $0.append(wait) } })
    }

    @Test func writesAndStreamsAccumulatedText() async throws {
        let backend = ScriptedBackend(.anthropicAPI, [.text("Um "), .text("dois"), .done()], [.text("Um "), .text("dois"), .done()])
        #expect(try await generator(backend).generate(system: "s", prompt: "p", images: [], purpose: .summary) == "Um dois")
        var seen: [String] = []
        for try await text in generator(backend).streamText(system: "s", prompt: "p", images: [], purpose: .summary) { seen.append(text) }
        #expect(seen == ["Um ", "Um dois"])
        #expect(backend.requests[0].system == "s")
        #expect(backend.requests[0].messages.map(\.text) == ["p"])
        #expect(backend.requests[0].tools.isEmpty)
    }

    @Test func sendsTheChosenLevelExceptForSmallTasks() async throws {
        let backend = ScriptedBackend(.anthropicAPI)
        let settings = SettingsBox { $0.ai.efforts[ModelRef(backend: .anthropicAPI, model: "claude-opus-5-6")] = .xhigh }
        let generator = TextGenerator(router: ModelRouter(backends: [backend], settings: settings.reader))
        for purpose in [ModelPurpose.summary, .meetingAnswer, .quick] {
            _ = try await generator.generate(system: "", prompt: "p", images: [], purpose: purpose)
        }
        #expect(backend.requests.map(\.effort) == [.xhigh, .xhigh, nil])
    }

    @Test func retriesTemporaryErrorsWithGrowingWaits() async throws {
        let slept = MutexBox<[Duration]>([])
        let backend = ScriptedBackend(.anthropicAPI, [.fail(.overloaded)], [.fail(.network("x"))], [.fail(.rateLimited(retryAfter: 20))], [.text("ok"), .done()])
        #expect(try await generator(backend, slept: slept).generate(system: "", prompt: "p", images: [], purpose: .summary) == "ok")
        let waits = slept.withLock { $0 }
        #expect(waits.count == 3)
        #expect(waits[0] < waits[1])
        #expect(waits[2] == .seconds(20))
    }

    @Test func givesUpWhenRetryingCannotHelp() async throws {
        let cases: [([ScriptedBackend.Step], AgentError)] = [
            ([.fail(.unauthorized(.anthropicAPI))], .unauthorized(.anthropicAPI)),
            ([.fail(.rateLimited(retryAfter: 300))], .rateLimited(retryAfter: 300)),
        ]
        for (steps, expected) in cases {
            let backend = ScriptedBackend(.anthropicAPI, steps)
            await #expect(throws: expected) { try await generator(backend).generate(system: "", prompt: "p", images: [], purpose: .summary) }
            #expect(backend.requests.count == 1)
        }
        let always = ScriptedBackend(.anthropicAPI, [.fail(.overloaded)], [.fail(.overloaded)], [.fail(.overloaded)], [.fail(.overloaded)])
        await #expect(throws: AgentError.overloaded) { try await generator(always).generate(system: "", prompt: "p", images: [], purpose: .summary) }
        #expect(always.requests.count == 4)
    }

    @Test func anAnswerThatBreaksOffStartsAgainUnlessItWasShown() async throws {
        let hidden = ScriptedBackend(.anthropicAPI, [.text("Me"), .fail(.overloaded)], [.text("Tudo"), .done()])
        #expect(try await generator(hidden).generate(system: "", prompt: "p", images: [], purpose: .summary) == "Tudo")
        let shown = ScriptedBackend(.anthropicAPI, [.text("Me"), .fail(.overloaded)], [.text("Tudo"), .done()])
        await #expect(throws: AgentError.overloaded) {
            for try await _ in generator(shown).streamText(system: "", prompt: "p", images: [], purpose: .summary) {}
        }
        #expect(shown.requests.count == 1)
        #expect(shown.requests.first?.keepsSession == false)
    }

    @Test func refusalAndEmptyAnswersAreErrors() async {
        for steps: [ScriptedBackend.Step] in [[.done(.refusal)], [.text(" \n"), .done()], []] {
            await #expect(throws: AgentError.self) {
                try await generator(ScriptedBackend(.anthropicAPI, steps, steps, steps, steps)).generate(system: "", prompt: "p", images: [], purpose: .summary)
            }
        }
    }
}
