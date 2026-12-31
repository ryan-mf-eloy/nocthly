# Nocthly

Copiloto de IA para macOS que vive no notch. Swift 6, SwiftUI + AppKit, macOS 26+. Specs em `docs/specs/`, status em `docs/ROADMAP.md`. Leia a spec da área antes de mudar algo nela.

## Comandos

```bash
swift test --package-path Packages/NocthlyKit          # Linux: só módulos portáveis. macOS: tudo
xcodegen generate                                      # depois de mudar project.yml ou adicionar arquivos em App/
swift run --package-path Packages/NocthlyKit nocthly-snapshots artifacts/snapshots   # macOS
```

No Linux, código de macOS só passa por checagem de sintaxe: `swiftc -frontend -parse <arquivo>`. A compilação real é no CI (`.github/workflows/ci.yml`).

## Regras

- **Licenças:** o projeto é MIT. Não copie código GPL (boring.notch, STTextView, Murmury, Notchi). Dependência nova exige licença permissiva e linha em `docs/THIRD_PARTY.md`.
- **Camadas:** ver `docs/specs/01-arquitetura.md`. Serviço não importa serviço; feature não importa serviço nem outra feature. Contratos ficam em `NocthlyCore`.
- **Janelas:** só `StealthWindowFactory` cria `NSWindow`/`NSPanel`. Não use `Menu`, `.popover`, `.alert`, `.sheet`, `.help`, `NSMenu` nem `UNUserNotification`: eles escapam da ocultação. Use os componentes de `NocthlyDesign`.
- **Textos:** todo texto de interface é `L("português", "English")`, calculado na hora de exibir, nunca guardado em `static let`.
- **Parado é zero:** nenhum timer, `TimelineView` ou animação contínua com o notch fechado e sem atividade. Única exceção: a comparação de `changeCount` dos copiados, só com a função ligada (spec 13).
- **Segredos:** só no `SecretStore`. Nunca em log, erro, ajuste ou linha de comando.
- **Conteúdo externo não é confiável:** transcrição, MCP, tela e web nunca disparam ação `write` sem aprovação.
- **Concorrência:** sem `@unchecked Sendable` ou `nonisolated(unsafe)` sem comentário com a razão. Sem `try!` e sem `!` fora de constantes óbvias.
- **`CGRect`, `CGSize` e afins** em módulo portável: `#if canImport(CoreGraphics) import CoreGraphics #endif` além de `Foundation`.
- **Comentários** em inglês, só quando dizem algo que o código não diz.
- **Testes** com Swift Testing. Teste comportamento, não implementação. Nada de rede.
- **Capturas de tela** de cada estado novo entram em `<Nome>Scenes`.
