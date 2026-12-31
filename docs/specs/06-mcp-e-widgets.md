# 06 · MCP e widgets

Base: `modelcontextprotocol/swift-sdk` 1.0, que cobre as revisões 2024-11-05 a 2026-07-28, stdio, HTTP e OAuth.

## Catálogo

| Serviço | Endereço | Entrada |
|---|---|---|
| Notion | `https://mcp.notion.com/mcp` | OAuth, um clique |
| Granola | `https://mcp.granola.ai/mcp` | OAuth, um clique |
| Linear | `https://mcp.linear.app/mcp` | OAuth, um clique |
| Higgsfield | `https://mcp.higgsfield.ai/mcp` | OAuth, um clique |
| Slack | `https://mcp.slack.com/mcp` | Cliente OAuth da pessoa |
| Gmail / Agenda / Drive | `https://{gmailmcp,calendarmcp,drivemcp}.googleapis.com/mcp/v1` | Cliente OAuth da pessoa |
| GitHub | `https://api.githubcopilot.com/mcp/` | Token pessoal no cabeçalho |
| Obsidian | `https://127.0.0.1:27124/mcp/` | Chave do plugin Local REST API |

O catálogo guarda também o caminho de cada serviço (`SetupStep`): a página a abrir, já preenchida, e o formato dos valores que ela devolve. O Slack cria o app a partir do manifesto no link; o Google usa a página de cliente pessoal, que liga as APIs e serve para os três serviços; o GitHub abre o token com as permissões marcadas; o Obsidian abre o plugin.

Customizadas: HTTP com OAuth, cabeçalho ou sem autenticação; stdio com comando, argumentos e ambiente.

## Tela

- **Um campo no topo aceita qualquer coisa:** endereço, comando, `claude/codex/gemini mcp add …`, JSON `mcpServers` com um ou vários servidores, ou o nome de um serviço. Ele mostra o que entendeu, com logo e nome, antes de um botão. `mcp-remote <endereço>` vira a conexão direta. A área de transferência só é vista depois do clique no campo, e só é lida ali se o macOS não for perguntar.
- **Lista:** logo, nome e uma coisa só: ponto verde, estado, motivo em até três palavras ou "Entrar de novo". Abaixo, os serviços que faltam, só com logo e nome. Os de um clique vão para a lista na hora e conectam ali; os outros abrem o guia.
- **Guia:** uma frase e uma ação por página. O último campo reconhece o que foi colado (ID, segredo, token ou o JSON do Google, que também pode ser solto ou escolhido) e segue sozinho quando completa.
- **Detalhe:** três linhas, "Ler", "Alterar" e "Apagar", cada uma com Livre, Perguntar ou Nunca. "Apagar" nunca tem Livre. Um grupo com ferramentas diferentes mostra "Misto"; abrir o grupo mostra só as exceções. Soltar um grupo de mudanças, ou perder exceções, dá para desfazer.
- **Comandos** passam sempre pela pergunta "Rodar neste Mac?": o que ele faz em palavras, o comando inteiro, aviso se há uma chave nele, e as variáveis com o valor atrás de um clique. Mudar o comando pergunta de novo. Vários servidores colados juntos também passam por ela.
- Uma conexão que nunca funcionou some ao cancelar. Remover e sair da conta pedem confirmação.

## Conexão

- OAuth com PKCE, retorno em `http://127.0.0.1:<porta>/callback` e navegador padrão. Tokens no Keychain.
- O certificado local do plugin do Obsidian só é aceito para `127.0.0.1` e depois de a pessoa confirmar a impressão digital.
- Reconexão com espera crescente e teto de 5 tentativas; depois mostra o erro e um botão.
- Conecta ao abrir o app se estiver ligada; falhas não atrasam a abertura.

## Ferramentas

- Nome para o modelo: `<serviço>_<ferramenta>`, até 64 caracteres, com sufixo de hash se colidir.
- Acesso: `readOnlyHint` → `read`; `destructiveHint` → `destructive`; sem anotação → `write`. A pessoa pode mudar para livre, perguntar ou nunca, mas `destructive` nunca vira "livre".
- As anotações vêm do servidor e não são confiáveis: um servidor customizado começa com tudo em "perguntar".

## Widgets

Ordem de escolha para o resultado de uma ferramenta:

1. **MCP App**, se a ferramenta declara `ui://`.
2. **Mapeador do serviço**: página e busca do Notion, reunião do Granola, item do Linear, conversa do Slack, evento da Agenda, mídia do Higgsfield, item do GitHub.
3. **Genérico**, a partir de `structuredContent` ou JSON no texto: lista de objetos vira lista ou tabela; objeto vira campos; URL de mídia vira galeria; o resto vira documento.
4. Nenhum, se o resultado for vazio ou só uma confirmação.

Enquanto a ferramenta roda, o painel mostra um cartão com ícone do serviço e a ação em curso; o widget toma o lugar dele.

## MCP Apps

`WKWebView` com armazenamento não persistente e um esquema próprio por view. O host implementa `ui/initialize`, `tool-input`, `tool-result`, `tool-cancelled`, `size-changed`, `ui/open-link`, `ui/message`, `ui/update-model-context`, `ui/request-display-mode`, `ui/resource-teardown` e repassa `tools/call` só para ferramentas visíveis ao app.

- CSP montada a partir dos domínios declarados; sem declaração, sem rede.
- Links abrem no navegador após confirmação. Navegação do quadro principal é bloqueada.
- Chamadas `write` feitas pela view passam pela mesma aprovação.
- O tema (cores, fonte, modo escuro) vai no contexto do host.
