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
| R28 | Abrir puxando o notch com dois dedos | `NocthlyNotch` | Mac |
| R29 | Arquivos no chat | `NocthlyFiles`, `NocthlyAgents`, `AssistantFeature` | Mac |
| R30 | Falar em vez de digitar | `NocthlyAudio`, `NocthlyDesign` | Mac |
| R31 | Agendas do Google e do Outlook, com resposta a convites | `NocthlyMCP`, `NocthlySystem` | Mac |
| R32 | Várias contas por conexão, telas "Conectadas" e "Adicionar" | `NocthlyMCP`, `ConnectionsFeature` | Mac |
| R33 | Ações nos cartões das conexões | `NocthlyMCP`, `NocthlyAgents`, `AssistantFeature` | Mac |
| R34 | O que o assistente sabe: preferências, conhecimento, jargões e memória | `NocthlyStore`, `NocthlyAgents`, `SettingsFeature` | Mac |
| R35 | Aviso discreto antes de cada reunião da agenda | `NocthlyCore`, `NocthlyShell`, `MeetingsFeature` | Mac |
| R36 | GitLab, Superhuman, PostHog e vidIQ; GitHub por login ou token | `NocthlyMCP`, `ConnectionsFeature` | Mac |
| R37 | Criar eventos na agenda pedida, e o motivo de cada serviço quando ele recusa | `NocthlyMCP`, `NocthlyAgents` | Mac |
| R38 | Idioma escolhido na reunião; reunião e nota ligadas ao evento da agenda | `NocthlyMeetings`, `MeetingsFeature`, `NotesFeature` | Mac |
| R39 | Vários cofres do Obsidian, cada um com a sua conta | `NocthlyMCP`, `ConnectionsFeature` | Mac |
| R40 | Figma, por token ou pelo app dele | `NocthlyMCP`, `ConnectionsFeature` | Mac |
| R41 | Skills no formato aberto Agent Skills | `NocthlyFiles`, `NocthlyAgents`, `SettingsFeature` | Mac |
| R42 | Citar notas, reuniões, eventos, conexões e skills com "@" | `NocthlyAgents`, `NocthlyDesign`, `AssistantFeature` | Mac |
| R43 | Agenda em dia, semana e mês, com as agendas compartilhadas | `NocthlyMCP`, `MeetingsFeature` | Mac |

As agendas diretas (R31) dependem também de registrar o app no Google e na Microsoft: ver [AGENDAS](AGENDAS.md). A conta do Mac funciona sem isso. Entrar no GitHub com um clique (R36) também: ver [GITHUB](GITHUB.md). A transcrição na nuvem (R11) é opcional e pede uma chave da Deepgram ou da ElevenLabs.

Nada está `pronto`: isso só acontece depois do roteiro em um Mac de verdade. O pacote para baixar está na [spec 12](specs/12-qualidade-e-release.md): falta a conta de desenvolvedor da Apple para notarizar.
