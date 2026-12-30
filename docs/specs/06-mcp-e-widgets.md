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

Customizadas: HTTP com OAuth, cabeçalho ou sem autenticação; stdio com comando, argumentos e ambiente; ou colando o JSON `mcpServers` usado por outros apps.

## Conexão

- OAuth com PKCE, retorno em `http://127.0.0.1:<porta>/callback` e navegador padrão. Tokens no Keychain.
- O certificado local do plugin do Obsidian só é aceito para `127.0.0.1` e depois de a pessoa confirmar a impressão digital.
- Reconexão com espera crescente e teto de 5 tentativas; depois mostra o erro e um botão.
- Conecta ao abrir o app se estiver ligada; falhas não atrasam a abertura.

## Ferramentas

- Nome para o modelo: `<serviço>_<ferramenta>`, até 64 caracteres, com sufixo de hash se colidir.
- Acesso: `readOnlyHint` → `read`; `destructiveHint` → `destructive`; sem anotação → `write`. A pessoa pode mudar para perguntar, permitir ou bloquear, mas `destructive` nunca vira "permitir".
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
