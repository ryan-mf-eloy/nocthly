import Foundation
import NocthlyCore

/// Invented content for `DesignScenes`.
enum DesignSamples {
    /// One model of each line, with the levels it really has.
    static let models: [ModelInfo] = {
        // Each has a drawing of its own.
        let geminis = [
            "gemini-4-carbon", "gemini-4-neon", "gemini-helium", "gemini-4-hydrogen", "gemini-3.8-flash", "gemini-3.5-flash-lite", "gemini-3.1-pro-preview",
        ]
        func model(_ backend: BackendID, _ id: String, _ efforts: ReasoningEffort...) -> ModelInfo {
            ModelInfo(ref: ModelRef(backend: backend, model: id), name: id, efforts: efforts, defaultEffort: .medium)
        }
        return ["claude-fable-5-2", "claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5"].map {
            model(.anthropicAPI, $0, .low, .medium, .high, .xhigh, .max)
        } + ["gpt-6.3-astra", "gpt-6.2-sol"].map {
            model(.openAIAPI, $0, .low, .medium, .high, .xhigh, .max)
        } + ["gpt-6.1-terra", "gpt-6-luna"].map {
            model(.openAIAPI, $0, .off, .low, .medium, .high, .xhigh, .max)
        } + geminis.map {
            model(.geminiAPI, $0, .low, .medium, .high)
        }
    }()

    /// Friday, 15 January 2027.
    static let now = Date(timeIntervalSince1970: 1_800_020_520)

    static var projects: [Project] {
        [
            Project(name: L("Lançamento 1.0", "Launch 1.0"), symbol: "airplane", colorHex: Project.colors[0]),
            Project(name: "Aurora", symbol: "building.2", colorHex: Project.colors[4]),
            Project(name: L("Casa nova", "New house"), symbol: "🏡", colorHex: Project.colors[2]),
        ]
    }

    static var markdown: String {
        L("""
        # Plano da semana

        Fechar a **versão 1.0** até quinta e *só depois* pensar no resto. Detalhes em [example.com](https://example.com).

        ## Pronto para sair
        - [x] Congelar o escopo
        - [ ] Gravar a demonstração
          - roteiro com a Marina
          - legenda em inglês

        1. Rodar `swift test`
        2. Publicar ~~na sexta~~ na quinta

        > Quem revisa por último aperta o botão.

        | Etapa | Dona | Dias |
        |:--|:--|--:|
        | Textos | Marina | 2 |
        | Vídeo | Theo | 1,5 |
        """, """
        # Plan for the week

        Ship **version 1.0** by Thursday and think about the rest *later*. Details at [example.com](https://example.com).

        ## Ready to go
        - [x] Freeze the scope
        - [ ] Record the demo
          - script with Marina
          - captions in Portuguese

        1. Run `swift test`
        2. Publish ~~on Friday~~ on Thursday

        > Whoever reviews last pushes the button.

        | Step | Owner | Days |
        |:--|:--|--:|
        | Copy | Marina | 2 |
        | Video | Theo | 1.5 |
        """)
    }

    static var code: String {
        L("O limite é lido uma vez, na abertura:", "The limit is read once, at launch:") + """


        ```swift
        /// Reads the limit and falls back to 8.
        func limit(from settings: Settings) -> Int {
            let value = settings["limit"] ?? "8"
            return Int(value) ?? 8 // never nil
        }
        ```

        ---

        ```json
        { "limit": 12, "sync": true, "name": "nocthly" }
        ```

        ![\(L("Diagrama do fluxo", "Flow diagram"))](https://example.com/flow.png)
        """
    }
}
