# 05 · Agentes

## Backends

Todos implementam `AgentBackend` e emitem os mesmos `AgentEvent`.

| Backend | Como fala | Autenticação |
|---|---|---|
| `anthropicAPI` | Messages API, SSE | Chave |
| `openAIAPI` | Responses API, SSE, `store: false` | Chave |
| `geminiAPI` | Interactions API, SSE | Chave |
| `claudeCLI` | `claude -p` com `stream-json` | A do CLI |
| `codexCLI` | `codex app-server`, JSONL por stdio | A do CLI |
| `antigravityCLI` | `agy acp`, ACP v1 por stdio | A do CLI |
| `appleOnDevice` | Foundation Models | Nenhuma |

### Regras para os CLIs

- O app executa o binário oficial que a pessoa instalou, sem modificá-lo. **Nunca** lê, guarda ou repassa tokens, nem abre tela de login própria. Sem login, mostra o comando a executar no Terminal.
- Na interface, `claudeCLI` se chama "Claude Agent". O texto do ajuste diz que o uso conta na assinatura e que a chave de API é o caminho recomendado pela Anthropic para apps de terceiros.
- Ferramentas internas de shell e arquivos do CLI ficam desligadas ou negadas. O CLI alcança as ferramentas do Nocthly pelo `nocthly-bridge`. Se o socket não abre, ele responde sem ferramentas e sem dizer que as tem, o app avisa uma vez e tenta de novo na próxima resposta.
- Processos nascem em uma pasta de trabalho vazia do app, com ambiente mínimo e `PATH` do shell de login. São encerrados quando a tarefa é cancelada e quando o app fecha.
- Procura do binário: `PATH` do shell de login, `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`.

Claude: `claude -p --input-format stream-json --output-format stream-json --verbose --include-partial-messages --strict-mcp-config --mcp-config <json> --tools "" --allowedTools "mcp__nocthly__*" --system-prompt <texto> [--model <id>] [--resume <id>]`. Login verificado com `claude auth status`. Nunca usar `--bare`, que ignora a assinatura.

## Laço do agente (`AgentRuntime`)

1. Monta o prompt: identidade, idioma, data, instruções da pessoa, contexto marcado como dado não confiável.
2. Envia mensagens e ferramentas. Com mais de 40 ferramentas, envia as nativas e uma ferramenta `find_tools` que busca as demais por texto.
3. Para cada chamada: política da ferramenta → aprovação, se preciso → execução → resultado de volta ao modelo. Leituras do mesmo passo rodam em paralelo.
4. Repete até terminar, com teto de 24 passos.
5. Grava cada mensagem ao concluir. Cancelar mantém o texto parcial.

Erros temporários (429, 5xx, rede) repetem até 3 vezes com espera crescente, só se nada foi mostrado ainda. Resultado de ferramenta maior que 40 mil caracteres é cortado com aviso.

## Aprovação

| Acesso | Padrão | "Sempre permitir" |
|---|---|---|
| `read` | Roda direto | — |
| `write` | Pergunta | Sim |
| `destructive` | Pergunta | Não |

O "sempre" de uma ferramenta de conexão fica na própria conexão e acaba com ela: outra com o mesmo nome volta a perguntar. Respostas que ninguém pediu, como as automáticas da reunião, só usam ferramentas que leem, e nunca `screen_capture`.

A aprovação mostra serviço, ação e argumentos legíveis. Fechar o painel mantém o pedido pendente e mostra um aviso. Sem resposta em 10 minutos, nega.

## Injeção de instruções

Texto vindo de reunião, MCP, tela ou web entra entre marcadores de dado não confiável, e o prompt diz para não obedecer a ele. A defesa real é a aprovação: nenhum conteúdo externo consegue disparar uma ação `write` sem a pessoa ver.

## Ferramentas nativas

`notes_search`, `notes_read`, `notes_create`, `notes_update`, `meetings_search`, `meeting_current`, `calendar_events`, `reminder_create`, `screen_capture` (pede aprovação na primeira vez por conversa).

## Modelos por finalidade

`assistant`, `meetingAnswer`, `summary`, `quick`. A pessoa escolhe; sem escolha, o app usa o primeiro backend pronto na ordem: APIs, CLIs, Apple. Para `quick`, prefere o modelo local quando disponível.
