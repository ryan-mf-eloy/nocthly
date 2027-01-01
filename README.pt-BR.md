<p align="center"><img src="docs/assets/icon.svg" width="112" alt="Nocthly"></p>
<h1 align="center">Nocthly</h1>
<p align="center">Um copiloto de IA que vive no notch do seu Mac.</p>
<p align="center">
  <a href="https://github.com/ryan-mf-eloy/nocthly/actions/workflows/ci.yml"><img src="https://github.com/ryan-mf-eloy/nocthly/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licen%C3%A7a-MIT-8B7CFF" alt="Licença MIT"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-111" alt="macOS 26 ou mais recente">
  <img src="https://img.shields.io/badge/Swift-6-F05138" alt="Swift 6">
</p>
<p align="center"><a href="README.md">Read in English</a></p>

<p align="center"><a href="docs/assets/video/nocthly-en.mp4"><img src="docs/assets/video/preview-en.webp" width="860" alt="Prévia animada do filme do Nocthly: o notch abre os olhos, vira um painel, acompanha uma reunião e se fecha de novo"></a></p>
<p align="center"><a href="docs/assets/video/nocthly-en.mp4"><b>Ver o filme</b></a> (1 min 19 s, com som)<br><sub>Animação ilustrativa com dados fictícios, <a href="docs/video">feita com código</a>. As imagens abaixo são do app de verdade.</sub></p>

Fechado, ele parece o notch. Aperte um atalho e ele se abre em um assistente que conhece suas notas, suas reuniões e as ferramentas que você conecta. Depois some de novo.

Nativo em Swift. Código aberto. Sem servidor, sem conta, sem telemetria.

> [!NOTE]
> **Versão inicial.** Tudo aqui é compilado e testado pelo CI em Macs virtuais. O que precisa de um Mac real (o notch de verdade, chamadas, o trackpad, 120 Hz, suas contas) está em [docs/TESTE-NO-MAC.md](docs/TESTE-NO-MAC.md) e no [roadmap](docs/ROADMAP.md).

**Nesta página:** [O que ele faz](#o-que-ele-faz) · [Como usar](#como-usar) · [IA](#ia) · [Conexões](#conexões) · [Arquivos e drives](#arquivos-e-drives) · [Permissões](#permissões) · [Ocultação, sem exagero](#ocultação-sem-exagero) · [Privacidade](#privacidade) · [Instalar](#instalar) · [Compilar](#compilar) · [Como é feito](#como-é-feito) · [Contribuir](#contribuir) · [Licença](#licença)

## O que ele faz

<p align="center"><img src="docs/assets/screenshots/home.webp" width="780" alt="Início: uma linha para pedir qualquer coisa, o próximo evento e o que você usou por último"></p>

### Assistente

Ele procura nas suas notas, reuniões, documentos e ferramentas conectadas e responde com as fontes. Digite `@` para citar uma nota, uma reunião, um evento, um serviço ou uma skill: fica na pergunta como um link que abre. Anexe ou solte um PDF, uma planilha, uma imagem, uma gravação ou um vídeo. Ou fale: as palavras aparecem no campo, escritas no seu Mac, e você envia quando estiverem certas. Os resultados viram componentes feitos para cada serviço, não blocos de texto. Ler é livre; **enviar, mudar ou apagar espera o seu clique**, a não ser que você escolha sempre permitir aquela ação. Apagar sempre pergunta.

Os componentes também têm botões: aprovar ou mesclar um pull request, fechar uma issue, mover uma tarefa, responder uma mensagem ou um convite, ali mesmo. Você vê o que vai ser feito e com qual conta, e nada sai antes de confirmar.

| Responde com fontes | Pergunta antes de agir |
|---|---|
| ![Uma conversa que usou o Notion](docs/assets/screenshots/assistant.webp) | ![Uma mensagem do Slack esperando aprovação](docs/assets/screenshots/approval.webp) |

### Reuniões

Ele percebe a chamada e pergunta se deve ajudar. Se você aceitar, transcreve no seu Mac, com você e os outros separados, e guarda imagens do que os outros mostram. Quando dizem o seu nome e esperam uma resposta, ele procura nas suas notas e ferramentas e sugere uma, mostrada só para você. Pergunte algo e feche o painel: a resposta continua sendo escrita, e o notch avisa quando fica pronta. No fim: resumo, decisões e tarefas, que vão para os Lembretes com um clique.

Um pouco antes de uma reunião, o notch fechado cresce de leve para avisar, sem som e sem notificação: 5, 10, 15 ou 30 minutos antes, ou nunca. O idioma você escolhe na própria reunião, e a próxima começa com ele. Reuniões e notas acham sozinhas o evento delas na agenda, ou ficam soltas quando não há um, e você sempre pode mudar.

Veja o que vem por aí em lista, ou o **dia, a semana ou o mês** inteiro, com cada agenda na cor dela, também as compartilhadas.

| Durante | Depois |
|---|---|
| ![Uma reunião ao vivo com uma resposta sugerida](docs/assets/screenshots/meeting.webp) | ![Resumo, decisões e tarefas](docs/assets/screenshots/summary.webp) |

### Notas, capturas e gravações

| Notas | Capturas |
|---|---|
| ![O editor Markdown](docs/assets/screenshots/notes.webp) | ![O editor de capturas](docs/assets/screenshots/captures.webp) |
| Markdown formatado enquanto você digita, comandos com `/`, checklists, código, `[[links]]` entre notas, busca em tudo e IA na seleção, sempre como prévia. Pode espelhar em uma pasta, como um cofre do Obsidian. | Área, janela ou tela. Setas, formas, texto, números, desfoque que não dá para desfazer, corte e reconhecimento de texto. Gravação com o seu microfone e o som do Mac, e um corte simples no fim. |

### Projetos

Cada assunto no seu lugar: um cliente, um produto, a casa nova. Um projeto tem as suas reuniões, notas e conversas, algumas linhas sobre o que importa e as conexões que pode usar. **O assistente só alcança o que é do projeto de que vocês estão falando.** As reuniões entram no projeto certo sozinhas, aprendendo com onde você colocou as últimas.

<p align="center"><img src="docs/assets/screenshots/project.webp" width="780" alt="A página de um projeto: reuniões, notas e conversas, o que importa sobre ele e as suas conexões"></p>

### O que você copiou e o que está tocando

| Copiados | Tocando agora |
|---|---|
| ![O que foi copiado: um link, uma cor, código, uma imagem, arquivos](docs/assets/screenshots/clipboard.webp) | ![O player com a capa, a linha do tempo e os controles](docs/assets/screenshots/player.webp) |
| Texto, links, imagens, arquivos e cores, cada um com a sua cara, e o link com a imagem e o título da página. Um clique copia de novo, e dá para arrastar para fora. **Senhas ficam de fora**: o que vem marcado como secreto, o que vem de um app de senhas, o que é copiado com um campo de senha aberto e o que parece chave ou cartão. É uma rede, não uma garantia. Desligado até você ligar, guardado só neste Mac. | Músicas, vídeos e podcasts de qualquer app, com a capa, uma linha do tempo que se arrasta e os controles que aquele app aceita. Fechado, o notch mostra a capa pequena e as barras em movimento. |

## Como usar

Aperte <kbd>⌃</kbd><kbd>⌥</kbd><kbd>N</kbd>. É só isso que você precisa lembrar; o resto está na tela.

| Atalho | O que faz |
|---|---|
| <kbd>⌃⌥N</kbd> | Abre e fecha |
| <kbd>⌃⌥P</kbd> | Abre pronto para perguntar |
| <kbd>⌃⌥M</kbd> | Nota rápida |
| <kbd>⌃⌥V</kbd> | O que você copiou, pronto para buscar |
| <kbd>⌃⌥K</kbd> | O que está tocando |
| <kbd>⌃⌥4</kbd> | Captura uma área |
| <kbd>⌃⌥5</kbd> | Grava a tela |
| <kbd>⌃⌥⌘N</kbd> | Esconde tudo na hora |
| <kbd>⌘1</kbd> a <kbd>⌘8</kbd> | Vai para uma tela, com o teclado no painel |

Todos os globais podem ser trocados ou removidos em Ajustes.

**Com dois dedos no trackpad:** para baixo sobre o notch abre; para os lados troca de tela, ou volta de um detalhe; para cima ou uma pinça fecha.

**Ele nunca tira você do que está fazendo.** Abrir o painel não mexe no seu cursor: continue digitando no seu app enquanto clica, rola e desliza no Nocthly. O teclado só é emprestado quando você clica em um lugar de escrever, e volta sozinho ao enviar, com Esc ou com um clique fora.

## IA

<p align="center"><img src="docs/assets/screenshots/settings.webp" width="640" alt="Ajustes: os serviços que respondem e o modelo de cada tipo de trabalho"></p>

Use um ou vários e escolha o modelo para cada tipo de trabalho. Sem escolha, responde a sua assinatura; sem ela, a sua chave.

| Provedor | Com chave de API | Com a sua assinatura |
|---|---|---|
| Claude | Sim, o caminho que a Anthropic recomenda para apps de terceiros | Pelo app de linha de comando `claude` que você instalou |
| GPT | Sim | Pelo `codex` |
| Gemini | Sim | Pelo `agy` (Antigravity) |
| Apple | No próprio Mac, sem chave | |

- Os modelos e os níveis de esforço são os que cada serviço oferece de verdade: a lista vem do serviço, e um modelo sem níveis não mostra o controle. No máximo, cada modelo tem um efeito só dele.
- Os apps de linha de comando rodam como você os instalou, com o seu login. O Nocthly nunca lê, guarda nem repassa os tokens deles.
- As chaves ficam no Keychain.

### Para ele conhecer você

Ajustes > Assistente tem cinco partes: as suas **preferências** (nome, tom, tamanho das respostas, instruções), as **skills** dele (como você quer que um tipo de trabalho seja feito, no formato aberto [Agent Skills](https://agentskills.io), escritas ali ou trazidas de uma pasta ou arquivo), o **conhecimento** que ele pode consultar (arquivos, pastas e textos, para tudo ou para um projeto), os seus **jargões** (o que um termo quer dizer e como soa, para as reuniões também acertarem) e a **memória** dele, que pergunta antes de guardar e que você pode ler, corrigir e apagar.

## Conexões

<p align="center"><img src="docs/assets/screenshots/connections.webp" width="640" alt="Serviços conectados"></p>

| Como | Serviços |
|---|---|
| Com um clique | Notion, Granola, Linear, Higgsfield, Atlassian, Todoist, ClickUp, Airtable, GitLab, Sentry, PostHog, Intercom, Stripe, Superhuman, vidIQ |
| Com credenciais que você cria | Slack, Gmail, Google Agenda, Google Drive, GitHub, Figma, Obsidian (plugin Local REST API, com quantos cofres você tiver) |
| Qualquer outro servidor [MCP](https://modelcontextprotocol.io) | Por endereço, por comando ou colando o JSON que outros apps usam |

**Várias contas do mesmo serviço** convivem sem se misturar: cada uma diz de quem é, e as aprovações e os componentes dizem qual está agindo.

**As suas agendas** vêm das contas do Mac (Ajustes do Sistema > Contas de Internet) ou entrando no Google ou no Outlook direto pelo app. O segundo caminho pede que quem monta o app o registre uma vez: [docs/AGENDAS.md](docs/AGENDAS.md). Uma reunião que está nos dois aparece uma vez. Peça ao assistente para marcar algo e ele mostra o evento, com convidados e agenda, antes de criar.

**O GitHub** aceita um token ou a entrada pelo navegador: [docs/GITHUB.md](docs/GITHUB.md).

O servidor diz quais das suas ferramentas só leem. O Nocthly não acredita na palavra dos que você adiciona à mão: neles, tudo começa perguntando. Ferramenta que apaga sempre pergunta.

## Arquivos e drives

O que o app guarda como arquivo vai para uma pasta só, com uma subpasta para reuniões, capturas e, se você quiser, notas. Escolha este Mac ou a pasta de um drive que você já tem instalado: iCloud Drive, Google Drive, Dropbox, OneDrive ou Box. O app do próprio drive leva para a nuvem, então não há conta para conectar. O banco de dados fica sempre no Mac e, se o drive estiver fora do ar, o que falta vai quando ele voltar.

## Permissões

Pedidas uma por vez, quando você usa o que precisa delas. Quando é preciso ir aos Ajustes do Sistema, um cartão pequeno se encosta na janela e mostra qual chave ligar.

| Para | O macOS pede |
|---|---|
| Acompanhar reuniões | Microfone e Áudio do Sistema |
| Capturas, gravações, imagens da reunião, testar a ocultação | Gravação de Tela |
| A sua voz em uma gravação, ou falar em vez de digitar | Microfone |
| O seu dia | Calendários |
| Guardar tarefas | Lembretes |
| Guardar arquivos na pasta de um drive | Acesso a esse drive |
| Consultar as pastas que você põe no conhecimento | Acesso a essas pastas |
| Guardar o que você copia, se este macOS perguntar | Ler o que outros apps copiam |
| Controlar o Música, o Spotify, o TV, o QuickTime Player ou o VLC, só quando o caminho de sempre não chega a eles ou se você escolher só os caminhos oficiais | Automação |

## Ocultação, sem exagero

Toda janela pede ao macOS para ficar fora das capturas, e o app **testa no seu Mac** se isso funciona e mostra o resultado. A Apple chama essa opção de legada, alguns métodos antigos de captura a ignoram e uma atualização pode mudar tudo. Os pontos laranja e roxo de microfone e captura de tela sempre aparecem, e também algumas janelas do sistema, como a de escolher arquivos. Não conte com isso para algo que não pode ser visto de jeito nenhum.

**Avise as pessoas quando for transcrever.** Em muitos lugares é lei. O Nocthly pede essa confirmação antes de cada reunião e tem uma mensagem pronta para colar.

## Privacidade

| O quê | Para onde vai | Quando |
|---|---|---|
| O que você pede e o contexto necessário | O provedor de IA que você escolheu | Ao enviar |
| A transcrição de uma reunião | O provedor de IA que você escolheu | Inteira no fim, para o resumo. Trechos durante, para ideias ao vivo e respostas sugeridas, se ligadas |
| Trechos das suas notas e ferramentas | O provedor de IA que você escolheu | Quando uma resposta precisa deles, também uma sugerida em reunião, se ligada |
| Imagens | O provedor de IA que você escolheu | Se você anexar, ou se as imagens da reunião estiverem ligadas |
| Arquivos que você anexa | O provedor de IA que você escolheu | Com a sua pergunta: o próprio arquivo, se o provedor o abre, ou o texto lido no seu Mac |
| As suas preferências, jargões e memória | O provedor de IA que você escolheu | Com cada pergunta, em resumo |
| Chamadas de ferramentas | O serviço conectado | Quando o assistente o usa |
| Arquivos | A pasta que você escolheu | Ao salvar. Na pasta de um drive, é ele que envia para a nuvem |
| Áudio | Nenhum lugar. É descartado por padrão | Vai para a Deepgram ou a ElevenLabs só se você ligar a transcrição na nuvem, com a sua chave. A confirmação de cada reunião avisa |
| Links que você copiou | A própria página | Quando o item está na tela, para mostrar a imagem e o título, sem cookies. Links que parecem particulares nunca são abertos. Dá para desligar |
| O que você copiou | Nenhum lugar. O assistente não enxerga | Um item só vai para a IA quando você pergunta sobre ele |
| O que está tocando | Nenhum lugar. O assistente não enxerga | Quando o app pergunta ao próprio Spotify o que toca, porque o caminho de sempre não diz ou você escolheu só os oficiais, a capa é buscada no servidor do Spotify |

Os outros pedidos não levam conteúdo seu: a lista de modelos do seu provedor, as suas conexões quando o app abre, para saber as ferramentas delas, os modelos de fala (da Apple ou, se você escolher o motor multilíngue, da Hugging Face), as imagens nos resultados de um serviço e a página de versões no GitHub, quando você procura uma atualização.

Ajustes > Privacidade exporta os seus dados e os apaga. Ficam os ajustes, as chaves de IA e de transcrição e o que um programa de linha de comando guarda das próprias conversas. O mesmo em palavras simples, com o que um advogado ainda precisa revisar: [docs/PRIVACIDADE.md](docs/PRIVACIDADE.md).

Texto de reuniões, ferramentas, web e tela é tratado como não confiável: nunca causa uma ação que você não aprovou, na hora ou com "Sempre permitir". Detalhes em [docs/specs/11-privacidade-e-seguranca.md](docs/specs/11-privacidade-e-seguranca.md).

## Instalar

Precisa do macOS 26 ou mais recente, em Apple silicon. Em um Mac sem notch, ele desenha uma pílula no lugar.

Ainda não há versão publicada. Baixe o app da última [execução do CI](https://github.com/ryan-mf-eloy/nocthly/actions/workflows/ci.yml) (artefato `app`, precisa de uma conta no GitHub) ou compile. Ele não é notarizado: na primeira vez, vá em Ajustes do Sistema > Privacidade e Segurança e escolha **Abrir Mesmo Assim**. Depois de uma atualização, o macOS pede a sua senha uma vez antes de dar as suas chaves à versão nova; o Nocthly avisa antes.

<p align="center"><img src="docs/assets/screenshots/welcome.webp" width="640" alt="Primeiro uso"></p>

O primeiro uso leva menos de um minuto: ensina o atalho, encontra os apps de IA que você já tem e oferece as permissões. Tudo pode ser pulado.

## Compilar

Com o Xcode 26:

```bash
open Nocthly.xcodeproj
```

O projeto é gerado a partir de `project.yml`. Depois de mudá-lo ou de adicionar arquivos em `App/`:

```bash
xcodegen generate
```

Os módulos ficam em um pacote Swift. No Mac, isto compila e testa todos; no Linux, os que não usam as interfaces da Apple:

```bash
swift test --package-path Packages/NocthlyKit
```

Para desenhar todas as telas em PNG, nos dois idiomas, em um Mac:

```bash
swift run --package-path Packages/NocthlyKit nocthly-snapshots artifacts/snapshots
```

## Como é feito

SwiftUI para o que você vê, AppKit para janelas, texto e captura, concorrência estrita em tudo. `App/` só cria os serviços e abre a casca; o resto está em `Packages/NocthlyKit`.

```mermaid
flowchart TB
  App --> Shell[NocthlyShell<br>notch, telas, atalhos, avisos]
  App --> Services
  Shell --> Features
  Features --> Design[NocthlyDesign<br>componentes, rosto, widgets]
  subgraph Features[Telas]
    direction LR
    Home[Início] ~~~ Assistant[Assistente] ~~~ Meetings[Reuniões] ~~~ Notes[Notas] ~~~ Projects[Projetos] ~~~ Capture[Capturas] ~~~ Clipboard[Copiados] ~~~ Player ~~~ Connections[Conexões] ~~~ Settings[Ajustes]
  end
  subgraph Services[Serviços]
    direction LR
    Store[Store<br>SQLite, busca] ~~~ Agents[Agents<br>provedores, ferramentas, aprovação] ~~~ MCP ~~~ MeetingsS[Meetings] ~~~ Audio ~~~ CaptureS[Capture] ~~~ ClipboardS[Clipboard] ~~~ Media ~~~ System
  end
  Design --> Core
  Services --> Core[NocthlyCore<br>modelos, contratos, estado do notch]
```

- Um serviço não conhece outro serviço. Uma tela não conhece um serviço. Eles se encontram nos contratos do `NocthlyCore`.
- Só uma fábrica cria janelas, para nenhuma nascer visível às capturas. Um teste lê o código para garantir.
- Fechado e parado, ele não faz nada: nenhum timer, nenhuma animação. A única exceção é o histórico do que foi copiado, depois que você o liga: o macOS não avisa quando algo é copiado, então o app compara um número.

| Onde | O quê |
|---|---|
| [docs/specs](docs/specs) | 16 especificações, do produto ao release |
| [docs/design](docs/design) | Maquetes da direção visual |
| [docs/video](docs/video) | O filme, em código |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Cada requisito e em que ponto está |
| [docs/TESTE-NO-MAC.md](docs/TESTE-NO-MAC.md) | O que conferir em um Mac real |
| [docs/THIRD_PARTY.md](docs/THIRD_PARTY.md) | Dependências, fontes, logos e suas licenças |
| [CLAUDE.md](CLAUDE.md) | As regras do código, para pessoas e agentes |

Cada mudança no código é compilada e testada no Linux e em duas versões do macOS. O CI também abre o app de verdade em modo demonstração e guarda as imagens, um vídeo e o `.app`.

## Contribuir

Issues e pull requests são bem-vindos. Leia antes a especificação da área, siga as regras do [CLAUDE.md](CLAUDE.md) e adicione uma cena para cada estado novo de uma tela. Sem código GPL: o projeto é MIT. Se você tem um Mac com notch, percorrer o [docs/TESTE-NO-MAC.md](docs/TESTE-NO-MAC.md) é a ajuda mais útil hoje.

## Licença

[MIT](LICENSE). Nomes e logos de produtos são de seus donos, aparecem só para identificar cada serviço e não indicam parceria. As dependências estão em [docs/THIRD_PARTY.md](docs/THIRD_PARTY.md).
