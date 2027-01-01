# 01 · Arquitetura

Swift 6 com concorrência estrita, SwiftUI para conteúdo e AppKit para janelas, texto e captura. `App/` só cria os serviços e abre a casca (`NocthlyShell`); tudo mora em `Packages/NocthlyKit`.

## Módulos

```
Portáveis (compilam e testam no Linux)
  NocthlyCore       modelos, contratos, estado do notch, ajustes
  NocthlyStore      SQLite (GRDB) + FTS5, espelho das notas, pastas das reuniões
  NocthlyAgents     provedores, laço do agente, ferramentas nativas
  NocthlyMCP        conexões, OAuth, catálogo, dados de widgets, host de MCP Apps
  NocthlyMeetings   coordenação da reunião, detecção de chamado, insights, projeto de cada reunião
  NocthlyClipboard  o que é copiado: percebe, decide se guarda, lê e devolve
  NocthlyMedia      o que está tocando em qualquer app, e os comandos
  NocthlyFiles      lê os arquivos que a pessoa anexa: texto, tabelas, imagens e fala
  NocthlyDemo       serviços falsos e dados de exemplo
  nocthly-bridge    executável: liga stdio de um CLI ao app por socket Unix

Só macOS
  NocthlyDesign     tokens, componentes, rosto, Markdown, widgets
  NocthlyNotch      painel, geometria, animação, ocultação
  NocthlyShortcuts  atalhos globais e o campo que os grava
  NocthlyAppViews   telas de MCP Apps em WKWebView isolado
  NocthlyEditor     editor Markdown (TextKit 2)
  NocthlyCapture    ScreenCaptureKit, Vision, anotação
  NocthlyAudio      microfone, áudio do sistema, SpeechAnalyzer, detector de chamadas
  NocthlySystem     Chaves do Mac (`KeychainDrawer`), EventKit, permissões, item de login, busca de versão nova
  HomeFeature, AssistantFeature, MeetingsFeature, NotesFeature,
  CaptureFeature, ConnectionsFeature, SettingsFeature, ClipboardFeature,
  PlayerFeature, ProjectsFeature
  NocthlyShell      junta o notch, as telas, os atalhos, os avisos e as atividades
  nocthly-snapshots executável: renderiza cada tela em PNG
  nocthly-hear      executável: mede quanto a fala demora para virar texto
```

`Vendor/` guarda código de terceiros que não é um pacote Swift, sem mudanças: hoje, só o mediaremote-adapter (spec 15).

## Regras de dependência

- Módulos portáveis que tocam o macOS (`Clipboard`, `Media`, `Files`) têm só uma camada fina sob `#if os(macOS)`. O que decide fica fora dela e é testado no Linux.
- `NocthlyCore` não depende de nada. Todos dependem dele.
- Módulos de serviço (`Store`, `Agents`, `MCP`, `Meetings`, `Audio`, `Capture`, `System`, `Clipboard`, `Media`, `Files`) não se importam entre si. Falam pelos protocolos do Core: `NocthlyFiles` ouve uma gravação por `SpeechReading`, que `NocthlyAudio` cumpre.
- Módulos `*Feature` dependem de `NocthlyCore`, `NocthlyDesign` e, quando preciso, `NocthlyEditor`. Nunca de um módulo de serviço nem de outra feature. Duas exceções, pelos tipos que a tela manipula: `CaptureFeature` usa `NocthlyCapture` (documento de anotação e seleção de área) e `SettingsFeature` usa `NocthlyShortcuts`.
- `services.projectDesk` diz o projeto em uso, igual para todas as telas. Ver spec 14.
- Uma tela que quer perguntar algo ao assistente usa `services.handoff.ask(_:in:)`, com texto, contexto e arquivos.
- Quem precisa do conteúdo de um arquivo usa `services.files` (`FileReading`): `describe` é rápido, `read` é completo e tem limites.
- `NocthlyShell` conhece as telas e o notch, e recebe os serviços prontos em um `AppServices`. Por isso ele roda igual com dados de exemplo.
- Só `App/` conhece os módulos de serviço. Ele cria o `AppServices` e entrega à casca.

## Contrato das telas

Cada feature expõe uma raiz `public struct <Nome>RootView: View` com `init(services: AppServices, notch: NotchModel, settings: SettingsStore)`. A tela lê a rota em `notch.state.route` e navega com `notch.send(.open(...))`.

Cada feature também expõe `public enum <Nome>Scenes { public static func all() -> [SnapshotScene] }`, com os estados que importam: vazio, normal, erro e carregando.

## Estado e concorrência

- Módulos de UI usam isolamento padrão no `MainActor`. Serviços são `actor` ou tipos `Sendable`.
- Fluxos contínuos são `AsyncStream`. Quem consome cancela a `Task`; quem produz trata `onTermination`.
- Nada de `Task.detached` sem motivo escrito, nem `@unchecked Sendable` sem a razão em comentário.

## Arquivos em disco

`~/Library/Application Support/Nocthly/`: `nocthly.sqlite`, `settings.json`, `Attachments/` (imagens das notas), `Files/<id>/` (arquivos das conversas), `Meetings/<id>/`, `Clips/<id>/`, `Recordings/<id>/` (só a gravação em curso, ou a que uma queda deixou), `exports.json`, `cli/`, `bridge.sock`. Capturas vão para a pasta escolhida; padrão `~/Pictures/Nocthly`.

## Decisões

| Decisão | Motivo |
|---|---|
| macOS 26+ | SpeechAnalyzer e Foundation Models |
| Sem sandbox, fora da App Store | O sandbox impede executar os CLIs |
| Textos nos dois idiomas no ponto de uso, `L("Notas", "Notes")` | Impossível esquecer uma tradução, troca sem reiniciar e funciona no Linux |
| GRDB em vez de SwiftData | FTS5 e testes no Linux |
| XcodeGen com projeto versionado | Abre direto no Xcode e gera no Linux |
| Sem código GPL | O projeto é MIT |
