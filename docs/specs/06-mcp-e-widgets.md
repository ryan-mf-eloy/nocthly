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
| GitLab | `https://gitlab.com/api/v4/mcp` | OAuth, um clique |
| Sentry | `https://mcp.sentry.dev/mcp` | OAuth, um clique |
| PostHog | `https://mcp.posthog.com/mcp` | OAuth, um clique |
| Intercom | `https://mcp.intercom.com/mcp` | OAuth, um clique |
| Stripe | `https://mcp.stripe.com` | OAuth, um clique |
| Superhuman | `https://mcp.mail.superhuman.com/mcp` | OAuth, um clique. Plano Business ou maior |
| vidIQ | `https://mcp.vidiq.com/mcp` | OAuth, um clique. As consultas gastam créditos da pessoa |
| Slack | `https://mcp.slack.com/mcp` | Cliente OAuth da pessoa |
| Gmail / Agenda / Drive | `https://{gmailmcp,calendarmcp,drivemcp}.googleapis.com/mcp/v1` | Cliente OAuth da pessoa |
| GitHub | `https://api.githubcopilot.com/mcp/` | Entrar com o GitHub (app da pessoa, ou um clique se o build trouxer o app) ou token pessoal |
| Obsidian | `https://127.0.0.1:<porta>/mcp/`, um por cofre (27124 de fábrica) | Chave do plugin Local REST API, lida do cofre escolhido |
| Figma | `https://api.figma.com` (API pública) ou `http://127.0.0.1:3845/mcp` (app do Figma) | Token pessoal, ou nada com o app aberto |

O catálogo guarda também o caminho de cada serviço (`SetupStep`): a página a abrir, já preenchida, e o formato dos valores que ela devolve. O Slack cria o app a partir do manifesto no link; o Google usa a página de cliente pessoal, que liga as APIs e serve para os três serviços; o GitHub, com token, pergunta o que ele pode fazer (ler e comentar, ou também merge e CI) e abre a página com as permissões da escolha (`SetupStep.choices`); o Obsidian abre o plugin.

**Dois caminhos no mesmo serviço.** `CatalogEntry.ways` guarda as outras formas de entrar, cada uma como seria a entrada só com ela. O GitHub tem duas: entrar pelo navegador e token. A tela abre na primeira e a outra é um botão discreto no canto; um token colado em qualquer uma vai para o lugar certo. `way(of:)` diz por qual caminho uma conexão salva entrou, então as que já tinham token continuam iguais e trocam a chave, não o app. O GitHub não registra clientes sozinho e exige o segredo mesmo com PKCE: sem `NocthlyGitHubClientID` e `NocthlyGitHubClientSecret` no build, o guia leva a pessoa a criar o app dela; com os dois, é um clique, e o `ConnectionManager` põe o segredo no Keychain só para o app do build no endereço do catálogo (`ServiceRegistration`). Passo a passo em `docs/GITHUB.md`.

**Obsidian, um por cofre.** Cada cofre é um servidor do plugin, com porta e chave próprias, e vira uma conta como as outras (ver "Contas"). O guia lista os cofres que o Obsidian conhece (`VaultFinding`, lido de `obsidian.json`); a pessoa escolhe um e o app lê a porta e a chave que o plugin guardou nele, e só dele. Se dois cofres usam a mesma porta, só o primeiro aberto responde: a tela diz isso e leva às configurações do plugin para trocar uma delas. Sem o plugin, sem acesso à pasta ou com um cofre que não aparece, sobra colar a chave.

**Figma.** O servidor MCP do Figma na web só aceita clientes aprovados por eles. Ficam dois caminhos: um token pessoal, em qualquer plano, com que o próprio Nocthly fala com a API (`FigmaServer`: arquivos, desenho, imagem, comentários, arquivos de um time), ou o servidor que o app do Figma abre no Mac, que pede o Dev Mode. O token vai no cabeçalho `X-Figma-Token`, só para `api.figma.com`. Um link colado já diz o arquivo e a camada. Comentar pede aprovação.

**GitLab próprio.** Colar `gitlab.empresa.com` no campo leva a `https://gitlab.empresa.com/api/v4/mcp`. Qualquer servidor com esse caminho ganha os cartões e as ações do GitLab.

Ao PostHog vão `x-posthog-mcp-mode: cli` e `x-posthog-split-writes: true`: em vez de centenas de ferramentas, duas, `exec-read`, que só lê, e `exec-write`, que pede permissão sempre.

Ao GitHub vai também o cabeçalho `X-MCP-Toolsets: default,actions`: as ferramentas de sempre e as das execuções do CI. O que o token não permite, o GitHub recusa.

Um serviço só entra como "um clique" se a documentação dele aceita qualquer cliente e o servidor registra o Nocthly sozinho (registro dinâmico). Por isso ficam de fora, e continuam possíveis pelo campo: Asana, Box, Zoom e HubSpot (pedem um app da pessoa), Vercel e Dropbox (só clientes aprovados), monday e Canva (alguém precisa liberar o cliente). O Intercom da Europa tem outro endereço, `https://mcp.eu.intercom.com/mcp`, que se cola no campo. Slack, Google e GitHub não registram clientes, então não há caminho oficial que poupe a pessoa de criar o seu.

Customizadas: HTTP com OAuth, cabeçalho ou sem autenticação; stdio com comando, argumentos e ambiente.

## Tela

- **Duas abas, "Conectadas" e "Adicionar".** Quem ainda não conectou nada começa em "Adicionar". A busca do cabeçalho procura nas duas ao mesmo tempo, também pela conta e pelo nome que a pessoa deu.
- **Conectadas:** uma linha por serviço, com logo ao lado do nome, quantas contas (só quando há mais de uma) e uma coisa só à direita: ponto verde, estado, ou o motivo em até três palavras com o botão que resolve. O que espera a pessoa vem primeiro, e fica ali até funcionar. Sem internet, uma frase no topo e um ícone por linha.
- **A linha abre no lugar** (`NExpandableRow`) e mostra as contas: de quem é, como está, ligada ou não, e "Adicionar conta". Com uma conta só, o clique vai direto para a página dela e a seta abre a linha. Se o serviço não diz de quem é a conta, a linha oferece "Dar um nome".
- **Adicionar:** o campo que aceita qualquer coisa e o catálogo inteiro. Um ponto verde marca o que já está conectado; o clique ali adiciona outra conta. No Obsidian, outra conta é outro cofre.
- **Agendas** têm uma linha própria, com as logos de onde vêm: em "Conectadas" quando já há alguma conta, e sempre em "Adicionar"; ver abaixo.
- **Teclado:** setas para cima e para baixo percorrem o que está à vista, para os lados abrem e fecham um serviço, Return entra. ⌘V na aba "Conectadas" leva o que foi copiado para o campo.
- **O campo aceita qualquer coisa:** endereço, comando, `claude/codex/gemini mcp add …`, JSON `mcpServers` com um ou vários servidores, ou o nome de um serviço. Ele mostra o que entendeu, com logo e nome, antes de um botão. `mcp-remote <endereço>` vira a conexão direta. A área de transferência só é vista depois do clique no campo, e só é lida ali se o macOS não for perguntar.
- Os serviços de um clique vão para "Conectadas" na hora e conectam ali; os outros abrem o guia. No catálogo há só logo e nome, no menor número de linhas de até 8.
- **Guia:** uma frase e uma ação por página. O último campo reconhece o que foi colado (ID, segredo, token ou o JSON do Google, que também pode ser solto ou escolhido) e segue sozinho quando completa.
- **Detalhe:** três linhas, "Ler", "Alterar" e "Apagar", cada uma com Livre, Perguntar ou Nunca. "Apagar" nunca tem Livre. Um grupo com ferramentas diferentes mostra "Misto"; abrir o grupo mostra só as exceções. Soltar um grupo de mudanças, ou perder exceções, dá para desfazer.
- **Comandos** passam sempre pela pergunta "Rodar neste Mac?": o que ele faz em palavras, o comando inteiro, aviso se há uma chave nele, e as variáveis com o valor atrás de um clique. Mudar o comando pergunta de novo. Vários servidores colados juntos também passam por ela.
- Uma conexão que nunca funcionou some ao cancelar. Remover e sair da conta pedem confirmação.

## Contas

- **De quem é:** depois do login, a conexão pergunta ao próprio serviço, só pelo que ele documenta e com as permissões que já tem (`AccountLookup`). Google: perfil do Gmail, agenda principal, `about` do Drive. Slack: `auth.test`. Outros: a ferramenta de leitura do servidor (`get_me` no GitHub, `notion-get-self`, `atlassianUserInfo`, `whoami` no Sentry, `user-info` no Todoist, `get_account_info` no Granola, `clickup_get_user`, `get_stripe_account_info`, `get_user` com `me` no GitLab, `vidiq_user_channels`, que não gasta créditos). Superhuman e PostHog: a página `userinfo` do login. Linear, Airtable, Intercom e Higgsfield não documentam nenhuma: vale o nome que a pessoa der. Uma ferramenta que a pessoa bloqueou não é usada. Conexões antigas ganham a conta sozinhas, sem entrar de novo. A resposta vem de fora: vira uma linha curta e sem caracteres invisíveis.
- **Outra conta:** o Google mostra a escolha de conta (`prompt=select_account consent`), e o GitHub também (`select_account`); quem entra de novo numa conta conhecida vai direto a ela (`login_hint`). O app que a pessoa criou para a primeira conta serve às outras, e aos outros serviços da mesma empresa: ID, escopos e segredo passam de uma para a outra dentro do gerenciador (`save(_:clientOf:)`), nunca pela tela. Se a empresa recusa a conta (o app pessoal do Google só aceita quem o criou; o do Slack é de um workspace), "Criar app" abre o guia.
- **A mesma conta duas vezes:** a conexão que já existia fica com o login novo, a nova sai e a tela avisa. Uma conexão antiga que entra na conta de outra não funciona até entrar com a sua. No GitHub, Atlassian, Sentry, ClickUp, Stripe e PostHog, uma pessoa pode dar acessos diferentes a cada login, então só a mesma chave conta como repetida.
- **Os nomes das ferramentas são para sempre** (`ConnectionConfig.toolKey`): a primeira conta tem `gmail_…`, as seguintes `gmail-2_…`, `gmail-3_…`. Remover, desligar ou reordenar contas não muda o nome das outras, e um nome que já foi usado nunca vai para outra conta (tabela `used_tool_key`), nem depois de remover: uma conversa antiga pode citá-lo. Conexões salvas antes disso guardam exatamente os nomes que tinham. Entrar com outra pessoa na mesma conexão troca o nome.
- **O modelo sabe de quem é cada ferramenta** só quando o serviço tem mais de uma conta: na descrição, ou, acima do limite de ferramentas, em `find_tools`, que junta a mesma ferramenta de todas as contas em uma resposta. Quando importa qual conta usar e a pessoa não disse, ele pergunta. Em um projeto, só ouve falar das contas que o projeto permite.
- **`ServiceAccounts`** diz como chamar cada conta (o nome que a pessoa deu, ou o endereço) e é o mesmo em aprovações, widgets, notas, projetos e ajustes. Com uma conta só, ninguém vê nada a mais.
- Permissões, projetos, apagar e exportar são por conta.

## Conexão

- **Cabeçalhos:** o texto colado pode trazer vários. O `Authorization`, ou o primeiro, é a chave e tem campo; os outros seguem com ela no Keychain, uma linha cada (`X-Team: 7`), e ficam quando só a chave muda. Se falta o valor de um deles, a tela diz qual. `Host`, `Content-Type`, `Accept` e os cabeçalhos do MCP nunca saem do texto colado.
- **Mais permissões:** quando uma ferramenta pede mais do que o login deu (`insufficient_scope`), a conexão mostra "Entrar de novo" e o clique pede o que já tinha mais o que falta. Nunca abre o navegador sozinha, e quem recusa segue com o login anterior.
- Recusa que chega de outro servidor de login (`iss` diferente) não tem o texto mostrado (RFC 9207).
- OAuth com PKCE, retorno em `http://127.0.0.1:<porta>/callback` e navegador padrão. Tokens no Keychain.
- O certificado local do plugin do Obsidian só é aceito para `127.0.0.1` e depois de a pessoa confirmar a impressão digital.
- Reconexão com espera crescente e teto de 5 tentativas; depois mostra o erro e um botão.
- Conecta ao abrir o app se estiver ligada; falhas não atrasam a abertura.
- **O que o serviço diz não se perde** (`RefusalReader`). Vários servidores, o Google entre eles, respondem à ferramenta que falhou com 400, 403 ou 404 e o motivo no corpo, e o transporte do SDK só guarda o número. O pedido passa por `GuardedRequestProtocol`, que entrega o motivo como resultado da ferramenta: o assistente lê e corrige. Ficam como vieram: 401, `insufficient_scope`, sessão vencida (404 com `Mcp-Session-Id`) e as respostas de sucesso. O motivo tem no máximo 600 caracteres e perde o que parece chave.
- **O número muda de sentido depois de conectar.** Ao conectar, 404 é "não há servidor MCP aqui". Numa ação, é "o serviço não encontrou o que foi pedido". API desligada no Google Cloud tem texto próprio, com o link para ligar.
- **Esquemas inteiros** (`SchemaReader`): `$ref` e `$defs` viram o próprio formato, e saem `readOnly`, `deprecated` e `x-…`. Nem todo modelo segue os ponteiros, e sem isso chama a ferramenta com o formato errado. Vale para as APIs e para a ponte dos CLIs.

## Agendas

O `CalendarHub` (Core) é o `CalendarService` do app: Início, Reuniões, a ferramenta `calendar_events` e a detecção da chamada leem todas as contas por ele. Como registrar o app no Google e na Microsoft está em `docs/AGENDAS.md`.

| Fonte | Quem | Lê | Responde | Cria |
|---|---|---|---|---|
| Mac | EventKit, com a permissão de Calendários | contas de Contas de Internet | Não: o EventKit não deixa. O convite abre no app Calendário | Sim, sem convidados |
| Google | cada conexão do catálogo `google-calendar` | `list_calendars`, `list_events` | `respond_to_event`, só na agenda da própria pessoa | `create_event`, com Meet |
| Outlook | Microsoft Graph, uma conta por login | `/me/calendars`, `calendarView` | `accept`, `tentativelyAccept`, `decline`, só nas agendas dela | `POST events`, com Teams e `transactionId` |

- **Junta:** pergunta a todas ao mesmo tempo e espera 1,5 s (10 s na ferramenta do assistente). Quem demora chega depois, como mudança. Uma fonte que falha fica com a última resposta boa, e a conta diz o que houve. O assistente é avisado de que falta agenda, sem saber de quem.
- **Criar** (`event_create`, sempre com aprovação): na agenda pedida pelo nome, ou na primeira conta própria que funciona, ou na do Mac. Com convidados, nunca na do Mac: o EventKit criaria o evento sem convidar ninguém e sem avisar. O pedido ao Outlook leva um número, que fica o mesmo até a confirmação: repetir não cria dois. Se a resposta se perde (`unconfirmed`), o assistente é avisado para conferir antes de tentar de novo. O mesmo aviso vale para toda ação de qualquer conexão que pode ter chegado ao serviço.
- **Uma vez só:** o mesmo UID do iCalendar na mesma hora é a mesma reunião; sem UID, título, início, fim e link iguais. Fica a cópia que pode ser respondida, com os convidados e o link que a outra tiver.
- **Esconder** vale por agenda (`AppSettings.Calendars.hidden`). Uma reunião some só quando todas as agendas dela estão escondidas.
- **Quando pergunta:** só quando alguém pede. A resposta do Google e do Outlook vale por 1 minuto; a do Mac é lida na hora, e o `refreshSourcesIfNecessary` roda no máximo a cada 5 minutos, junto de um pedido. Nenhum relógio.
- **Google:** só ferramentas de leitura, sem perguntar a cada leitura. As horas vão sem fuso, no fuso da pessoa. Séries que vierem inteiras são abertas aqui; uma ocorrência aberta assim não pode ser respondida.
- **Agendas compartilhadas no Google:** `list_calendars` só devolve as que a pessoa pôs na lista dela. As outras se adicionam pelo endereço (`AppSettings.Calendars`), e a leitura é a mesma. Uma agenda que só mostra livre ou ocupado aparece como "Ocupado". Uma que o Google recusa diz isso na linha dela, e não some calada. Eventos parecidos em agendas de pessoas diferentes não se juntam: só o mesmo UID conta. Pela conta do Mac, o Google só entrega as agendas marcadas em `calendar.google.com/calendar/syncselect`; a tela leva até lá.
- **Outlook:** código de autorização com PKCE, cliente público, `http://localhost:<porta>`, `common`; `offline_access User.Read Calendars.ReadWrite`. Tokens no Keychain, uma chave por conta; no banco, só o serviço e o endereço da conta. 429 e 503 esperam o `Retry-After`. Até 3 pedidos por vez em cada conta.
- **IDs:** `NocthlyGoogleClientID`, `NocthlyGoogleClientSecret` e `NocthlyMicrosoftClientID` no `Info.plist`, vindos de `App/Registration.xcconfig`, que no repositório fica vazio. Um serviço sem ID não é oferecido.
- **Falhas** em palavras: falta a aprovação do administrador (com o link para ele), a pessoa recusou, sem rede, as regras da empresa não deixam, o registro do app está errado. Só o login vencido pede "Entrar de novo"; o resto, "Tentar de novo".

**Tela.** Conexões > Agendas. Cada conta com logo, serviço e endereço, e suas agendas em entalhes com a cor delas: um clique esconde ou mostra. Embaixo, os caminhos para trazer outra: a conta do Mac, sempre, e "Google" e "Outlook" pelo navegador quando há ID. Pelo Mac, o app pede a permissão, abre Contas de Internet e diz só o que ligar; quando a conta chega ele percebe, comemora e volta sozinho. Se a pessoa fechou o painel, um aviso curto conta que chegou. A espera sobrevive ao painel fechado, tem fim (15 minutos nos Ajustes, 10 no navegador) e pode ser cancelada.

## Ferramentas

- Nome para o modelo: `<toolKey>_<ferramenta>`, até 64 caracteres, com sufixo de hash se colidir.
- Acesso: `readOnlyHint` → `read`; `destructiveHint` → `destructive`; sem anotação → `write`. A pessoa pode mudar para livre, perguntar ou nunca, mas `destructive` nunca vira "livre".
- As anotações vêm do servidor e não são confiáveis: um servidor customizado começa com tudo em "perguntar".

## Widgets

Ordem de escolha para o resultado de uma ferramenta:

1. **MCP App**, se a ferramenta declara `ui://`.
2. **Mapeador do serviço**, para os do catálogo.
3. **Genérico**, a partir de `structuredContent` ou JSON no texto. Reconhece pela estrutura: início e fim é evento; estado e responsável (ou prioridade, prazo, número) é tarefa; assunto e remetente é e-mail; autor e texto é mensagem; um número por data ou por nome é gráfico; vários números por item é tabela. O resto vira lista, campos, galeria ou documento.
   Imagens escritas dentro do texto ou dos dados (`data:image/…;base64`) viram imagem de verdade, para o modelo e para o widget: PNG, JPEG, GIF e WebP, até 4 por resultado e 2 MB cada. No texto fica `[image 1]`. O resultado de uma ferramenta com MCP App passa intacto.
4. Nenhum, se o resultado for vazio ou só uma confirmação.

O widget fica sobre o painel como o texto em volta: sem moldura, sem cartão, sem faixa de título. Todo widget começa com `NServiceHead`: a logo do serviço (18 pt) ao lado do nome, a conta quando há mais de uma e, discreto, o lugar (canal, base, projeto, dia).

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
- Uma linha com endereço é um link inteiro, com uma seta que aparece. Quando há o que fazer com ela, a linha abre no lugar e mostra as ações, com a saída para o serviço dentro. Listas crescem no lugar ("Mais 12").
- As linhas entram uma vez, em sequência; nada se anima de novo enquanto a resposta é escrita.
- O conteúdo é de fora: endereços passam pelo `LinkPolicy`, imagens de lugares desconhecidos esperam um clique e os limites de tamanho do mapeador valem para os campos novos. Uma imagem dentro do texto (`data:`) só vale inteira e com o tipo dos seus bytes; o resto vira `[image left out]`.

**PostHog.** Só a resposta de `call …` vira desenho: um número por dia é uma linha, várias séries são uma tabela. A ajuda, a busca e o esquema das ferramentas, e o formato que ele escreve para modelos, não aparecem.

## Ações

O que dá para fazer com a coisa que está na tela, ali mesmo: aprovar um pull request, responder um convite, mudar o status de uma tarefa. Uma `WidgetAction` é uma chamada já preenchida a uma ferramenta da mesma conexão de onde a coisa veio.

| Serviço | Coisa | Ações |
|---|---|---|
| GitHub | pull request | rodar de novo o que falhou, aprovar, mesclar (squash, merge ou rebase), comentar, pedir mudanças, fechar, reabrir |
| GitHub | issue | comentar, fechar, reabrir, atribuir a mim |
| GitLab | merge request | aprovar, mesclar, comentar, fechar, reabrir |
| GitLab | issue | comentar, fechar, reabrir |
| Linear, ClickUp | tarefa | mudar status, comentar, atribuir a mim |
| Jira | tarefa | mudar status (só se o servidor listar as transições), comentar, atribuir a mim |
| Todoist, Asana | tarefa | concluir, comentar, reabrir, atribuir a mim |
| Gmail | conversa | responder (vira rascunho), arquivar, excluir |
| Superhuman | conversa | arquivar (pergunta antes qual é a última mensagem, que o servidor exige), excluir |
| Google Calendar | evento | vou, talvez, não vou |
| Notion | página | comentar |
| Slack | conversa | responder ali |

**Quando existe.** `ActionRules` é uma tabela por serviço: para cada tipo de coisa, os nomes que a ferramenta pode ter e de onde sai cada argumento. A ação só aparece se a conexão tem a ferramenta agora, se o esquema dela aceita esses argumentos, se a pessoa não a bloqueou e se o estado permite (ninguém aprova o próprio pull request, reabre o que está aberto ou mescla um rascunho). Rodar o CI de novo aparece quando algo falhou ou quando o serviço não diz como foram as verificações; nesse caso fica por último, e a pergunta ao serviço diz se há o que rodar. A ação guarda a chave das ferramentas da conta (`toolKey`): se outra pessoa entrou na mesma conexão, o cartão antigo não age. Isso é decidido quando o cartão é desenhado, outra vez a cada mudança da conexão, e outra vez ao rodar. Uma conversa antiga de uma conexão que sumiu continua legível, sem ações.

**O que vai.** `Things` lê a identidade nos dados do resultado (dono, repositório, número, commit, conversa, agenda) e nunca no `Row.id`, que pode ter sufixo. Falta algo, como os status possíveis, quem é a pessoa, o último e-mail ou o commit de uma linha de lista: a ação leva uma `question` a uma ferramenta que só lê, feita quando a pessoa abre a ação. Mesclar leva o commit visto, e o GitHub ou o GitLab recusa se alguém enviou outro no meio. O GitLab marca tudo o que escreve como destrutivo, então cada ação passa também pela permissão, e ele mescla logo depois de responder.

**Na tela.** `ActionPanel` fica logo abaixo do título da coisa; na agenda, os convites ficam sob a linha do tempo; numa mensagem de um canal, o botão aparece sob o ponteiro. Até três à mão, as outras atrás de "mais". Um clique troca o mesmo lugar pela confirmação: o que vai acontecer, com o nome real da coisa, a marca do serviço, a conta e o que mais segue junto, e nunca o título que veio de fora quando há um nome. Se precisa de texto, o campo pega o teclado emprestado e o devolve ao confirmar ou voltar. Depois vem o trabalho, o resultado e o novo estado no próprio cartão, ou o motivo em palavras do serviço com "Tentar de novo" e "Abrir no…". O texto escrito não se perde ao voltar, ao falhar nem ao fechar o painel: `WidgetDesk` é da conversa, não da tela.

**Aprovação.** O clique na confirmação é a aprovação de uma ferramenta que escreve. A que o servidor marca como destrutiva, e a que a pessoa pôs em "Perguntar", passam também pela `ApprovalQueue`: o cartão mostra que falta permitir, e o pedido usa as mesmas palavras do cartão. Tudo passa por `ToolHub.perform`: esquema, política, projeto da conversa e tamanho valem como para o modelo. Nada do conteúdo do cartão dispara uma ação.

**Depois.** Cada ação feita vira um `WidgetDeed`, guardado com a conversa, apagado e exportado com ela. Os cartões são redesenhados com o que foi feito depois da resposta que os trouxe (o de uma resposta mais nova já mostra como as coisas estão, menos o que o serviço não conta, como a sua aprovação num pull request ou o e-mail que você arquivou: isso continua valendo), e o modelo recebe a lista junto da próxima mensagem da pessoa, como dado: o que foi feito, quando, em qual conta e por quem.

Fora da lista: o que não tem ferramenta confirmada na documentação do serviço ou no esquema. No Slack, resultados de busca não têm ações, porque o canal só vem dentro do texto.

## Prévia da ação

`ActionPreview` desenha o que vai existir se a pessoa aprovar: a mensagem no canal, o e-mail, o evento no dia, a tarefa, a página, o lembrete. Diz com qual conta, quando há mais de uma. Só para ferramentas que criam; as que mudam ou apagam não têm desenho.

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
