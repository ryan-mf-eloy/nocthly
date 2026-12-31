# 06 · MCP e widgets

Base: `modelcontextprotocol/swift-sdk` 1.0, que cobre as revisões 2024-11-05 a 2026-07-28, stdio, HTTP e OAuth.

## Catálogo

| Serviço | Endereço | Entrada |
|---|---|---|
| Notion | `https://mcp.notion.com/mcp` | OAuth, um clique |
| Granola | `https://mcp.granola.ai/mcp` | OAuth, um clique |
| Linear | `https://mcp.linear.app/mcp` | OAuth, um clique |
| Higgsfield | `https://mcp.higgsfield.ai/mcp` | OAuth, um clique |
| Atlassian | `https://mcp.atlassian.com/v2/mcp` | OAuth, um clique |
| Todoist | `https://ai.todoist.net/mcp` | OAuth, um clique |
| ClickUp | `https://mcp.clickup.com/mcp` | OAuth, um clique |
| Airtable | `https://mcp.airtable.com/mcp` | OAuth, um clique |
| Sentry | `https://mcp.sentry.dev/mcp` | OAuth, um clique |
| Intercom | `https://mcp.intercom.com/mcp` | OAuth, um clique |
| Stripe | `https://mcp.stripe.com` | OAuth, um clique |
| Slack | `https://mcp.slack.com/mcp` | Cliente OAuth da pessoa |
| Gmail / Agenda / Drive | `https://{gmailmcp,calendarmcp,drivemcp}.googleapis.com/mcp/v1` | Cliente OAuth da pessoa |
| GitHub | `https://api.githubcopilot.com/mcp/` | Token pessoal no cabeçalho |
| Obsidian | `https://127.0.0.1:27124/mcp/` | Chave do plugin Local REST API |

O catálogo guarda também o caminho de cada serviço (`SetupStep`): a página a abrir, já preenchida, e o formato dos valores que ela devolve. O Slack cria o app a partir do manifesto no link; o Google usa a página de cliente pessoal, que liga as APIs e serve para os três serviços; o GitHub abre o token com as permissões marcadas; o Obsidian abre o plugin.

Um serviço só entra como "um clique" se a documentação dele aceita qualquer cliente e o servidor registra o Nocthly sozinho (registro dinâmico). Por isso ficam de fora, e continuam possíveis pelo campo: Asana, Box, Zoom e HubSpot (pedem um app da pessoa), Figma, Vercel e Dropbox (só clientes aprovados), monday e Canva (alguém precisa liberar o cliente). O Intercom da Europa tem outro endereço, `https://mcp.eu.intercom.com/mcp`, que se cola no campo. Slack, Google e GitHub não registram clientes, então não há caminho oficial que poupe a pessoa de criar o seu.

Customizadas: HTTP com OAuth, cabeçalho ou sem autenticação; stdio com comando, argumentos e ambiente.

## Tela

- **Um campo no topo aceita qualquer coisa:** endereço, comando, `claude/codex/gemini mcp add …`, JSON `mcpServers` com um ou vários servidores, ou o nome de um serviço. Ele mostra o que entendeu, com logo e nome, antes de um botão. `mcp-remote <endereço>` vira a conexão direta. A área de transferência só é vista depois do clique no campo, e só é lida ali se o macOS não for perguntar.
- **Agendas** são uma linha da lista, com as logos de onde vêm; ver abaixo.
- **Lista:** logo, nome e uma coisa só: ponto verde, estado, motivo em até três palavras ou "Entrar de novo". Abaixo, os serviços que faltam, só com logo e nome, no menor número de linhas de até 8. Os de um clique vão para a lista na hora e conectam ali; os outros abrem o guia.
- **Guia:** uma frase e uma ação por página. O último campo reconhece o que foi colado (ID, segredo, token ou o JSON do Google, que também pode ser solto ou escolhido) e segue sozinho quando completa.
- **Detalhe:** três linhas, "Ler", "Alterar" e "Apagar", cada uma com Livre, Perguntar ou Nunca. "Apagar" nunca tem Livre. Um grupo com ferramentas diferentes mostra "Misto"; abrir o grupo mostra só as exceções. Soltar um grupo de mudanças, ou perder exceções, dá para desfazer.
- **Comandos** passam sempre pela pergunta "Rodar neste Mac?": o que ele faz em palavras, o comando inteiro, aviso se há uma chave nele, e as variáveis com o valor atrás de um clique. Mudar o comando pergunta de novo. Vários servidores colados juntos também passam por ela.
- Uma conexão que nunca funcionou some ao cancelar. Remover e sair da conta pedem confirmação.

## Conexão

- **Cabeçalhos:** o texto colado pode trazer vários. O `Authorization`, ou o primeiro, é a chave e tem campo; os outros seguem com ela no Keychain, uma linha cada (`X-Team: 7`), e ficam quando só a chave muda. Se falta o valor de um deles, a tela diz qual. `Host`, `Content-Type`, `Accept` e os cabeçalhos do MCP nunca saem do texto colado.
- **Mais permissões:** quando uma ferramenta pede mais do que o login deu (`insufficient_scope`), a conexão mostra "Entrar de novo" e o clique pede o que já tinha mais o que falta. Nunca abre o navegador sozinha, e quem recusa segue com o login anterior.
- Recusa que chega de outro servidor de login (`iss` diferente) não tem o texto mostrado (RFC 9207).
- OAuth com PKCE, retorno em `http://127.0.0.1:<porta>/callback` e navegador padrão. Tokens no Keychain.
- O certificado local do plugin do Obsidian só é aceito para `127.0.0.1` e depois de a pessoa confirmar a impressão digital.
- Reconexão com espera crescente e teto de 5 tentativas; depois mostra o erro e um botão.
- Conecta ao abrir o app se estiver ligada; falhas não atrasam a abertura.

## Agendas

O `CalendarHub` (Core) é o `CalendarService` do app: Início, Reuniões, a ferramenta `calendar_events` e a detecção da chamada leem todas as contas por ele. Como registrar o app no Google e na Microsoft está em `docs/AGENDAS.md`.

| Fonte | Quem | Lê | Responde |
|---|---|---|---|
| Mac | EventKit, com a permissão de Calendários | contas de Contas de Internet | Não: o EventKit não deixa. O convite abre no app Calendário |
| Google | cada conexão do catálogo `google-calendar` | `list_calendars`, `list_events` | `respond_to_event`, só na agenda da própria pessoa |
| Outlook | Microsoft Graph, uma conta por login | `/me/calendars`, `calendarView` | `accept`, `tentativelyAccept`, `decline`, só nas agendas dela |

- **Junta:** pergunta a todas ao mesmo tempo e espera 1,5 s (10 s na ferramenta do assistente). Quem demora chega depois, como mudança. Uma fonte que falha fica com a última resposta boa, e a conta diz o que houve. O assistente é avisado de que falta agenda, sem saber de quem.
- **Uma vez só:** o mesmo UID do iCalendar na mesma hora é a mesma reunião; sem UID, título, início, fim e link iguais. Fica a cópia que pode ser respondida, com os convidados e o link que a outra tiver.
- **Esconder** vale por agenda (`AppSettings.Calendars.hidden`). Uma reunião some só quando todas as agendas dela estão escondidas.
- **Quando pergunta:** só quando alguém pede. A resposta do Google e do Outlook vale por 1 minuto; a do Mac é lida na hora, e o `refreshSourcesIfNecessary` roda no máximo a cada 5 minutos, junto de um pedido. Nenhum relógio.
- **Google:** só ferramentas de leitura, sem perguntar a cada leitura. As horas vão sem fuso, no fuso da pessoa. Séries que vierem inteiras são abertas aqui; uma ocorrência aberta assim não pode ser respondida.
- **Outlook:** código de autorização com PKCE, cliente público, `http://localhost:<porta>`, `common`; `offline_access User.Read Calendars.ReadWrite`. Tokens no Keychain, uma chave por conta; no banco, só o serviço e o endereço da conta. 429 e 503 esperam o `Retry-After`. Até 3 pedidos por vez em cada conta.
- **IDs:** `NocthlyGoogleClientID`, `NocthlyGoogleClientSecret` e `NocthlyMicrosoftClientID` no `Info.plist`, vindos de `App/Registration.xcconfig`, que no repositório fica vazio. Um serviço sem ID não é oferecido.
- **Falhas** em palavras: falta a aprovação do administrador (com o link para ele), a pessoa recusou, sem rede, as regras da empresa não deixam, o registro do app está errado. Só o login vencido pede "Entrar de novo"; o resto, "Tentar de novo".

**Tela.** Conexões > Agendas. Cada conta com logo, serviço e endereço, e suas agendas em entalhes com a cor delas: um clique esconde ou mostra. Embaixo, os caminhos para trazer outra: a conta do Mac, sempre, e "Google" e "Outlook" pelo navegador quando há ID. Pelo Mac, o app pede a permissão, abre Contas de Internet e diz só o que ligar; quando a conta chega ele percebe, comemora e volta sozinho. Se a pessoa fechou o painel, um aviso curto conta que chegou. A espera sobrevive ao painel fechado, tem fim (15 minutos nos Ajustes, 10 no navegador) e pode ser cancelada.

## Ferramentas

- Nome para o modelo: `<serviço>_<ferramenta>`, até 64 caracteres, com sufixo de hash se colidir.
- Acesso: `readOnlyHint` → `read`; `destructiveHint` → `destructive`; sem anotação → `write`. A pessoa pode mudar para livre, perguntar ou nunca, mas `destructive` nunca vira "livre".
- As anotações vêm do servidor e não são confiáveis: um servidor customizado começa com tudo em "perguntar".

## Widgets

Ordem de escolha para o resultado de uma ferramenta:

1. **MCP App**, se a ferramenta declara `ui://`.
2. **Mapeador do serviço**, para os do catálogo.
3. **Genérico**, a partir de `structuredContent` ou JSON no texto. Reconhece pela estrutura: início e fim é evento; estado e responsável (ou prioridade, prazo, número) é tarefa; assunto e remetente é e-mail; autor e texto é mensagem; um número por data ou por nome é gráfico; vários números por item é tabela. O resto vira lista, campos, galeria ou documento.
   Imagens escritas dentro do texto ou dos dados (`data:image/…;base64`) viram imagem de verdade, para o modelo e para o widget: PNG, JPEG, GIF e WebP, até 4 por resultado e 2 MB cada. No texto fica `[image 1]`. O resultado de uma ferramenta com MCP App passa intacto.
4. Nenhum, se o resultado for vazio ou só uma confirmação.

O widget fica sobre o painel como o texto em volta: sem moldura, sem cartão, sem faixa de título. Todo widget começa com `NServiceHead`: a logo do serviço (18 pt) ao lado do nome e, discreto, o lugar (canal, base, projeto, dia).

| Tipo | Forma | De onde vem |
|---|---|---|
| Tarefas, pull requests | uma linha cada: prioridade, número, estado desenhado, título, etiquetas, prazo, testes, revisão, responsável. Uma só vira página | `Row.detail = .issue` |
| Agenda | a linha do tempo (spec 03); vários dias, uma linha fina por dia; horários livres tracejados | `.events`, `freeTimes` |
| Mensagens | agrupadas por pessoa, com menções, reações e respostas | `.thread`, `.message` |
| E-mail | remetente, assunto, uma linha; conversa com a última aberta | `.mail` |
| Páginas, arquivos | emoji ou tipo, título, onde mora, quando; uma só vira leitura | `.page`, `about` |
| Reuniões | quando, título, pessoas, tarefas e decisões contadas; resumo dobrado | `.meeting` |
| Mídia | mosaico com a primeira maior; o que ainda está sendo feito mostra o progresso; áudio em linhas | `Media.state` |
| Números | número grande com variação e tendência, ou linha e barras com o valor sob o ponteiro | `figure` |
| Tabela, campos, lista | fios finos, números à direita, valores longos dobrados | o resto |

- `WidgetModel` guarda sempre o suficiente para ser lido sem `detail`, `about` ou `figure`: conversas antigas continuam abrindo.
- Uma linha com endereço é um link inteiro, com uma seta que aparece. Listas crescem no lugar ("Mais 12").
- As linhas entram uma vez, em sequência; nada se anima de novo enquanto a resposta é escrita.
- O conteúdo é de fora: endereços passam pelo `LinkPolicy`, imagens de lugares desconhecidos esperam um clique e os limites de tamanho do mapeador valem para os campos novos. Uma imagem dentro do texto (`data:`) só vale inteira e com o tipo dos seus bytes; o resto vira `[image left out]`.

## Prévia da ação

`ActionPreview` desenha o que vai existir se a pessoa aprovar: a mensagem no canal, o e-mail, o evento no dia, a tarefa, a página, o lembrete. Só para ferramentas que criam; as que mudam ou apagam não têm desenho.

- `missingKeys` lista todo argumento que o desenho não mostra por inteiro, e quem usa a prévia mostra esses valores ao lado. Conta como não mostrado: texto cortado (mais de 1.000 caracteres ou 18 linhas), caractere invisível (aparece como �), endereço escondido atrás de uma palavra no Markdown, tabela ou código que rola, data em outro fuso, campo desconhecido e qualquer parte de um objeto que não foi entendida.
- O endereço de e-mail nunca é trocado pelo nome.
- Nada na prévia é clicável.

## MCP Apps

`WKWebView` com armazenamento não persistente e um esquema próprio por view. O host implementa `ui/initialize`, `tool-input`, `tool-result`, `tool-cancelled`, `size-changed`, `ui/open-link`, `ui/message`, `ui/update-model-context`, `ui/request-display-mode`, `ui/resource-teardown` e repassa `tools/call` só para ferramentas visíveis ao app.

- CSP montada a partir dos domínios declarados; sem declaração, sem rede.
- Links abrem no navegador após confirmação. Navegação do quadro principal é bloqueada.
- Chamadas `write` feitas pela view passam pela mesma aprovação.
- O tema (cores, Geist, raios, modo escuro) vai no contexto do host. A página recebe as fontes por um endereço da própria origem, sem rede.
- Sem moldura: a página fica direto sobre o painel e a altura segue o conteúdo. Enquanto abre, uma palavra que só aparece depois de 350 ms; quando algo dá errado, uma linha com um botão.
