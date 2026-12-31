# Roadmap

Cada requisito, onde vive e em que ponto está. Requisitos em [`specs/00-produto.md`](specs/00-produto.md).

Estados: `a fazer` · `em curso` · `CI` (compila, testado e visto no CI) · `Mac` (aguarda teste em um Mac real, roteiro em `TESTE-NO-MAC.md`) · `pronto` (confirmado em um Mac real).

| ID | Requisito | Código | Estado |
|---|---|---|---|
| R01 | Disfarce no notch | `NocthlyNotch` | Mac |
| R02 | Atalhos globais | `NocthlyShortcuts`, `NocthlyShell` | Mac |
| R03 | Movimento e leveza | `NocthlyDesign`, `NocthlyNotch` | Mac |
| R04 | Fundos | `NocthlyDesign` | Mac |
| R05 | Rosto e ícone | `NocthlyDesign`, `App` | CI |
| R06 | Ocultação e autoteste | `NocthlyNotch` | Mac |
| R07 | Provedores de IA, modelos e nível de esforço | `NocthlyAgents` | Mac |
| R08 | Ferramentas e aprovação | `NocthlyAgents`, `AssistantFeature` | CI |
| R09 | Conexões MCP | `NocthlyMCP`, `ConnectionsFeature` | Mac |
| R10 | Widgets | `NocthlyMCP`, `NocthlyDesign`, `NocthlyAppViews` | CI |
| R11 | Escuta e transcrição | `NocthlyAudio`, `NocthlyMeetings` | Mac |
| R12 | Chamado e resposta | `NocthlyMeetings` | Mac |
| R13 | Insights e resumo | `NocthlyMeetings` | CI |
| R14 | Tela da reunião, com imagens automáticas | `NocthlyCapture`, `NocthlyMeetings` | Mac |
| R15 | Notas | `NocthlyEditor`, `NotesFeature` | Mac |
| R16 | Screenshots | `NocthlyCapture`, `CaptureFeature` | Mac |
| R17 | Gravação | `NocthlyCapture`, `CaptureFeature` | Mac |
| R18 | Ajustes e primeiro uso | `SettingsFeature` | Mac |
| R19 | Calendário, Lembretes, Atalhos | `NocthlySystem`, `App` | Mac |
| R20 | Dois idiomas | Todos | CI |
| R21 | O painel nunca tira a pessoa do app em que ela está | `NocthlyNotch`, `NocthlyDesign` | Mac |
| R22 | Gestos no trackpad | `NocthlyNotch` | Mac |
| R23 | Pasta geral e drives | `NocthlySystem`, `SettingsFeature` | Mac |
| R24 | Visual novo em todas as telas | `*Feature` | CI |
| R25 | Copiados | `NocthlyClipboard`, `ClipboardFeature` | Mac |
| R26 | Projetos | `NocthlyStore`, `NocthlyAgents`, `ProjectsFeature` | Mac |
| R27 | Tocando agora | `NocthlyMedia`, `PlayerFeature` | Mac |

Nada está `pronto`: isso só acontece depois do roteiro em um Mac de verdade. O pacote para baixar está na [spec 12](specs/12-qualidade-e-release.md): falta a conta de desenvolvedor da Apple para notarizar.
