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

- O app executa o binário oficial que a pessoa instalou, sem modificá-lo. **Nunca** lê, guarda ou repassa tokens, nem abre tela de login própria. Sem login, copia o comando e abre o Terminal.
- Nos Ajustes, a assinatura e a chave são dois caminhos da mesma linha: Claude, ChatGPT e Gemini.
- Na interface, `claudeCLI` se chama "Claude Agent". O texto do ajuste diz que o uso conta na assinatura e que a chave de API é o caminho recomendado pela Anthropic para apps de terceiros.
- Ferramentas internas de shell e arquivos do CLI ficam desligadas ou negadas. O CLI alcança as ferramentas do Nocthly pelo `nocthly-bridge`. Se o socket não abre, ele responde sem ferramentas e sem dizer que as tem, o app avisa uma vez e tenta de novo na próxima resposta.
- Processos nascem em uma pasta de trabalho vazia do app, com ambiente mínimo e `PATH` do shell de login. São encerrados quando a tarefa é cancelada e quando o app fecha.
- Procura do binário: `PATH` do shell de login, `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`.

Claude: `claude -p --input-format stream-json --output-format stream-json --verbose --include-partial-messages --strict-mcp-config --mcp-config <json> --tools "" --allowedTools "mcp__nocthly__*" --system-prompt-file <arquivo> [--model <id>] [--effort <nível>] [--resume <id>]`. Login verificado com `claude auth status`. Nunca usar `--bare`, que ignora a assinatura. Uma sessão que sumiu, ou que começou em outra conta (o Claude Code se recusa a continuá-la sem `--allow-account-switch`), dá lugar a uma nova, com o histórico guardado aqui.

Antigravity: `agy --settings <json> acp`. O ajuste nega shell, escrita e web do próprio programa. Se a versão instalada não o aceita, o Nocthly não a executa e pede para atualizar.

## Laço do agente (`AgentRuntime`)

1. Monta o prompt: identidade, idioma, data, o que o assistente sabe da pessoa (abaixo), instruções dela, contexto marcado como dado não confiável.
2. Envia mensagens e ferramentas. Com mais de 40 ferramentas, envia as nativas e uma ferramenta `find_tools` que busca as demais por texto.
3. Para cada chamada: política da ferramenta → aprovação, se preciso → execução → resultado de volta ao modelo. Leituras do mesmo passo rodam em paralelo.
4. Repete até terminar, com teto de 24 passos.
5. Grava cada mensagem ao concluir. Cancelar, ou fechar o app, mantém o texto parcial. Só a resposta que chegou ao fim deixa a conversa mais nova que a última mensagem; por isso a que foi cortada volta marcada "Interrompida", com o botão de responder de novo.
6. O título começa com as primeiras palavras e ganha outro depois da primeira resposta que chegar, mesmo que a primeira pergunta tenha ficado sem nenhuma. Nome dado pela pessoa nunca muda.

Erros temporários (429, 5xx, rede) repetem até 3 vezes com espera crescente, só se nada foi mostrado ainda. Resultado de ferramenta maior que 40 mil caracteres é cortado com aviso.

## Aprovação

| Acesso | Padrão | "Sempre permitir" |
|---|---|---|
| `read` | Roda direto | — |
| `write` | Pergunta | Sim |
| `destructive` | Pergunta | Não |

O "sempre" de uma ferramenta de conexão fica na própria conexão e acaba com ela: outra com o mesmo nome volta a perguntar. Respostas que ninguém pediu, como as automáticas da reunião, só usam ferramentas que leem, e nunca `screen_capture`.

A aprovação toma o lugar do campo de escrever. A pergunta diz o que acontece e para onde ("Enviar em #lançamento?"), `ActionPreview` desenha o que vai sair, e todo argumento que nem a pergunta nem o desenho mostram aparece em linhas de nome e valor. Um destino que não dá para ler inteiro na pergunta (número interno, vários nomes, caracteres invisíveis) também vai para as linhas. Nas linhas, um caractere invisível ou que inverte o texto vira uma marca visível. Uma nota que vai mudar aparece pelo título, e a linha diz se o texto entra no fim ou troca tudo. O que não cabe tem "Ver o resto" enquanto o fim não está à vista. O botão diz o verbo da ação, ou "Permitir" quando o nome só fala em ler. "Sempre permitir" fica no menu "…". O que é destrutivo tem "Agora não" como botão principal e não oferece "sempre".

Return e Esc só respondem com o teclado no painel. Nada permite antes de 700 ms, nem um clique: a pessoa pode estar no fim de uma frase ou indo clicar em parar, que ficava onde o botão aparece. Fechar o painel mantém o pedido pendente e mostra um aviso com o logo do serviço. Sem resposta em 10 minutos, nega.

Lembrar e esquecer passam pela mesma aprovação, com palavras próprias: "Lembrar disto?", a frase inteira (antes e agora, se corrige outra) e "Lembrar". O "sempre" delas é a escolha "Sozinho" da memória, e o menu diz isso.

## O que o assistente sabe da pessoa

Tudo se preenche em Ajustes > Assistente (spec 10) e vale para as APIs, os CLIs e as respostas da reunião, que recebem uma versão curta.

| Parte | O que entra no prompt | Teto |
|---|---|---|
| Preferências | Nome, o que faz, tom, tamanho, idioma e instruções livres. Nas reuniões, só nome, o que faz e instruções: a resposta é dita em voz alta, no idioma da pergunta | — |
| Jargões | Termo e significado. Os do projeto primeiro, depois os que têm significado | 1.800 caracteres, 600 no curto |
| Memória | As frases, marcadas como fatos, não como ordens | 2.200, 600 no curto |
| Skills | O nome e a descrição das ligadas. As instruções vêm por `skill_read`, quando uma serve | 4.000, 900 no curto |
| Conhecimento | Só os títulos do que há para buscar. O conteúdo vem pela ferramenta | 400, 200 no curto |

- Medido em português com o `o200k_base`: 264 tokens sem nada disso, 332 com todas as preferências, 1.168 com jargões e memória cheios, 376 na versão curta. A versão curta serve à reunião e ao modelo da Apple.
- **O prompt fica igual durante a conversa**, para o cache dos provedores valer. O que o assistente guarda em uma conversa não volta ao prompt dela, porque já está nas mensagens. O que a pessoa muda à mão, ou em outra conversa, entra na mensagem seguinte.
- O que é de um projeto só aparece nas conversas e reuniões dele.

**Conhecimento** (`KnowledgeStore`). Arquivos, pastas e textos. Só o texto fica guardado, em trechos com o título em que estão, no banco (FTS5). `knowledge_search` devolve trechos com a fonte e o lugar, primeiro os que têm todas as palavras. Em um projeto, só alcança o que é dele e o que vale para tudo. A resposta cita a fonte.

- Lê um arquivo por vez, em segundo plano, pelo `FileReading`. Fechar o app no meio não perde o que já foi lido: continua dali.
- Só relê o que mudou de data ou tamanho, e só ao abrir o assistente ou essa parte dos Ajustes, e ao buscar se a última olhada tem mais de um minuto. Não há relógio nem vigia de pastas. A busca espera pouco por uma leitura em curso e responde com o que já tem.
- Tetos por fonte: 1.000 arquivos (os mais recentes), 100 MB por arquivo e 1 GB no total, 1 milhão de caracteres e 10 minutos por arquivo, 20 mil trechos, 16 níveis. O que ficou de fora aparece contado na linha.
- Atalhos e links não são seguidos: nada fora da pasta é lido. Ficam de fora os itens ocultos, pacotes, código gerado, mídia e chaves.
- Se a pasta sumiu ou o macOS não deixou, a linha diz e oferece apontar de novo. O que já foi lido continua buscável.

**Skills** (`SkillLibrary`, no formato aberto [Agent Skills](https://agentskills.io): uma pasta com `SKILL.md`). O modelo vê nome e descrição e lê o resto quando a tarefa pede.

- As escritas ou adicionadas ficam em `Application Support/Nocthly/Skills`. As de `~/.agents/skills` e `~/.claude/skills` são lidas de onde estão, nunca alteradas, e só valem depois que a pessoa liga cada uma.
- Entram por uma pasta, um `.md`, um `.zip` ou `.skill`, ou escritas na tela. Atalhos para fora da pasta não são seguidos.
- Uma skill é instrução da pessoa, por isso não vai como dado não confiável. Ela não dá permissão nenhuma: o Nocthly não roda os scripts dela, e toda ação continua pedindo aprovação.

**Memória** (`MemoryRules`, no `ToolHub`). Três escolhas:

| Escolha | O que acontece |
|---|---|
| Pergunta antes (de fábrica) | Toda gravação passa pela aprovação |
| Sozinho | Guarda sem perguntar só se tudo o que o modelo viu na conversa foi escrito pela pessoa, em mensagens de até 600 caracteres, e nada parece íntimo. Resultado de ferramenta, imagem, anexo ou contexto na conversa faz perguntar, também depois de reabrir o app (`Conversation.hasNotes`) |
| Desligada | Não guarda nem usa. As ferramentas somem |

- Íntimo é segredo, saúde, dinheiro, contato ou algo de outra pessoa. O modelo diz se é, e uma lista de palavras e formatos confere, porque o modelo pode errar ou ser levado a isso. Na dúvida, pergunta.
- Uma memória tem até 400 caracteres. Uma repetida não entra duas vezes, e uma correção troca a antiga. Pedida para tudo, a que era de um projeto passa a valer em todos.
- A conversa mostra sempre uma linha discreta: "Guardado", "Corrigido" ou "Esquecido", a frase e "Desfazer". Se a pessoa já mudou aquilo à mão, o que ela escreveu vale mais e o "Desfazer" some.
- Respostas que ninguém pediu, como as da reunião, nunca guardam nada.

**Jargões fora do prompt.** Entram no vocabulário da transcrição e do ditado (`SpeechVocabulary`), alternados com os nomes dos convidados, até o teto do reconhecedor. No texto da reunião, `GlossaryCorrector` troca só o que a pessoa disse que se ouve no lugar do termo: palavras inteiras, na mesma fala, as mais longas primeiro e as do projeto na frente. A troca acontece antes de gravar, então resumo, busca e exportação já saem certos. Reuniões antigas não mudam.

## A conversa na tela

- **Cabeçalho:** histórico, título da conversa e "+" para uma nova; sem nenhum projeto criado, também o "…" que cria o primeiro (spec 14). O histórico é uma página da mesma tela, por dia, com busca e com o projeto em uso (spec 14).
- **Pergunta** em balão à direita, com os arquivos e imagens dela acima. Um clique abre o arquivo no app da pessoa. **Resposta** em texto direto sobre o painel, sem caixa. Widgets entram no meio do texto.
- **Trabalho:** o que veio antes de um texto (raciocínio e ferramentas) é uma linha só. Enquanto acontece, diz o que é ("Buscando no Notion"); depois vira a linha de fontes ("Notion · Notas · 2 fontes") e diz se algo falhou ou não foi permitido. Um clique abre os passos, com o que entrou e o que saiu.
- **Abaixo da última resposta:** copiar, responder de novo e, se ela termina com uma oferta clara ("Quer que eu…?"), um botão com o que foi oferecido. Gentilezas ("Posso ajudar com mais alguma coisa?") não contam. O botão só pergunta: qualquer ação que altere algo ainda passa pela aprovação.
- **Escrever:** uma linha sob um fio, com "+" (arquivos, tela ou janela), o texto, o projeto da conversa (um clique a move para outro), o modelo e enviar, que vira parar. Enviar devolve o teclado. Arquivos também entram soltos em qualquer ponto da tela, ou colados.
- **"@" cita algo:** notas, reuniões, eventos, conexões, skills e projetos. A lista abre sobre o campo ao digitar "@" e filtra pelo que vem depois; setas escolhem, Return ou Tab põem, Esc deixa como texto. Também no "+". Sem nada escrito, mostra até três de cada. O que foi citado é uma peça só, com a marca e o nome: o cursor passa por cima e apagar leva inteira. Na pergunta enviada, um clique abre o que é.
- **O que o modelo recebe de uma citação** (`ReferenceDelivery`): o conteúdo, lido na hora pelas mesmas ferramentas e no mesmo projeto da conversa, como dado não confiável, até 30 mil caracteres cada e 90 mil juntas. Uma conexão diz só qual usar. Nas mensagens seguintes vai a mesma coisa enquanto o app está aberto; depois, o nome e como ler de novo. Não alcança nada que a conversa já não alcançasse.
- **Falar em vez de digitar:** ver "Voz no campo".
- **Vazia:** até três sugestões tiradas do que a pessoa tem agora. Sem nada real, só o rosto.

## Arquivos

A pessoa anexa com o "+", soltando no painel aberto (assistente ou Início) ou colando. Até 10 por pergunta. O painel fechado não recebe nada solto.

### O caminho de um arquivo

1. `Attacher` mostra a ficha na hora, pede a `FileReading.describe` o que é, e `AttachmentsRepository.add` copia para `Files/<id>/`. A mensagem guarda só a ficha (`FileAttachment`), nunca os bytes.
2. Se o modelo em uso não abre o arquivo, a leitura começa antes de enviar. Um problema (senha, pasta, formato) aparece na ficha, e o arquivo não vai. Trocar de modelo refaz a conta.
3. Enviar durante a cópia espera e segue sozinho. Arquivos soltos durante uma resposta ficam no campo, para a próxima pergunta.
4. `FileDelivery` decide como cada arquivo vai, uma vez por resposta.

A ficha diz só o que falta: "só o texto", "só a fala", "fala e quadros" ou "só o começo". Quando o arquivo vai inteiro, não diz nada.

### Quem abre o quê (`FileSupport`)

| Provedor | Inteiro, dentro da pergunta | O resto |
|---|---|---|
| Claude API | PDF, até 100 páginas e 45 MB | texto, até 400 mil caracteres |
| OpenAI API | PDF, até 100 páginas e 45 MB | idem |
| Gemini API | PDF até 500 páginas; áudio até 2 h e vídeo até 45 min, 70 MB | idem |
| Claude Agent, Codex, Antigravity | nada: só recebem texto e imagens | texto, até 200 mil caracteres |
| Apple | nada | texto, até 5 mil caracteres |

- Os limites são de todos os arquivos da conversa juntos e ficam abaixo dos do serviço, porque cada passo da resposta reenvia e cobra tudo.
- Nada é guardado no servidor do provedor: não usamos as APIs de arquivos deles.
- Um CLI nunca recebe o caminho de um arquivo.
- Imagem vai como imagem. O modelo da Apple, que não vê, recebe o texto reconhecido nela.
- Áudio e vídeo, para quem não ouve: a fala transcrita neste Mac (`FileTranscriber`), com a hora de cada trecho, e até 8 quadros do vídeo. O idioma é o do ditado. O motor multilíngue só é usado se já estiver baixado, e a transcrição na nuvem nunca é usada com arquivos.
- Página de PDF ou slide que é só imagem: o texto é reconhecido no Mac; sem texto, vai a imagem.

### Conversa longa

O início do pedido precisa ficar igual, ou o cache do provedor se perde. Por isso o que um arquivo antigo recebeu só muda se outro arquivo chegar.

- A pergunta mais nova tem preferência. Quando o espaço acaba, um arquivo antigo vira só o nome, e o modelo é avisado.
- Acima de 20 MB no total, o arquivo só vai inteiro com a própria pergunta. Depois vai como texto.
- O que foi lido fica guardado ao lado do arquivo e não é lido de novo.
- Se o serviço recusa o pedido que leva um arquivo inteiro, a pergunta vai mais uma vez com o texto dele, e assim segue até o app fechar.

### Leitura (`NocthlyFiles`)

| Formato | Como |
|---|---|
| PDF | PDFKit; página sem texto passa pelo Vision |
| Word, Excel, PowerPoint (`.docx`, `.xlsx`, `.pptx`) | Leitor próprio de ZIP e XML. Títulos, listas e tabelas em Markdown; slides em ordem, com as notas |
| RTF, `.doc` | `NSAttributedString` |
| HTML, `.webarchive` | Leitor próprio. Sem WebKit, sem scripts |
| CSV, texto, código | Texto, com a codificação detectada |
| Imagens | ImageIO e Vision |
| Áudio, vídeo | AVFoundation e o Speech |
| Pages, Numbers, Keynote, `.xls`, `.ppt`, ODF | Não abrem: a ficha pede um PDF exportado. O formato do iWork não é documentado |

Todo arquivo é tratado como hostil. O tipo vem dos primeiros bytes, não do nome. Há limite de tamanho (100 MB; gravações, 2 GB), do que um ZIP abre (80 MB por parte, 300 MB ao todo), de caracteres e de tempo (90 segundos; gravações, 20 minutos). XML com DTD não é lido, e nenhuma referência externa é seguida, nem em vídeos. Pastas são recusadas.

### Guardar e apagar

`Files/` é 0700 e cada arquivo 0600. Os arquivos saem com a conversa (depois do prazo de desfazer), com "apagar conversas" ou "apagar tudo", e a limpeza da abertura leva os que nenhuma mensagem cita. A exportação os copia para `Conversas/Arquivos/<id>/`.

## Voz no campo

Um microfone ao lado de enviar, no assistente e na linha do início. Um clique começa, outro termina, e o que a pessoa diz aparece no campo enquanto ela fala. O que ainda pode mudar fica mais claro. **Nunca envia sozinho:** a pessoa lê, corrige e envia.

- As palavras entram onde está o cursor, ou no fim do que já estava escrito, com o espaço que faltar. Escrever ou apagar à mão termina o ditado: dali em diante o texto é da pessoa.
- Esc, ou o "x" ao lado do microfone, desiste e devolve o campo como estava.
- Termina sozinho depois de um tempo sem ninguém falar. Fechar o painel, dormir, perder o microfone ou começar uma chamada também terminam, e o texto fica.
- Não precisa do teclado: o painel continua sem tomar o foco.
- **Permissão** pelo guia do `PermissionCenter`. O painel sai da frente enquanto o macOS pergunta, e o ditado começa quando ele volta.
- **Idioma:** o do ditado, em Ajustes, Geral; sem ele, o do app. O das reuniões é outro, escolhido em cada uma (spec 07). A Apple baixa o idioma uma vez, com o progresso no botão.
- **Só neste Mac.** `VoiceDictation` usa o motor da Apple mesmo que as reuniões usem a nuvem. Nada é gravado.
- Funciona durante uma reunião transcrita, com um motor e uma entrada de microfone próprios. O que a pessoa dita também é ouvido pela reunião, como qualquer coisa dita em voz alta.

`FieldDictation` (Core) guarda o que acontece com o campo e é testado no Linux; `NDictationButton` e `NTextArea(voice:)` são a parte visível.

## Injeção de instruções

Texto vindo de reunião, MCP, tela, arquivo, web ou do conhecimento entra entre marcadores de dado não confiável, e o prompt diz para não obedecer a ele. A defesa real é a aprovação: nenhum conteúdo externo consegue disparar uma ação `write` sem a pessoa ver.

## Ferramentas nativas

`notes_search`, `notes_read`, `notes_create`, `notes_update`, `meetings_search`, `meeting_current`, `calendar_events`, `event_create`, `reminder_create`, `screen_capture` (pede aprovação na primeira vez por conversa), `knowledge_search` (só se há o que buscar), `skill_read` (só com alguma skill ligada), `memory_save` e `memory_forget` (só com a memória ligada).

## Modelos por finalidade

`assistant`, `meetingAnswer`, `summary`, `quick`. A pessoa escolhe; sem escolha, o app usa o primeiro backend pronto na ordem: assinaturas (CLIs), chaves (APIs), Apple. Para `quick`, prefere o modelo local e depois as chaves, porque abrir um programa para um título demora mais que o título.

## Modelos e nível de raciocínio

A lista e os níveis são os que cada serviço oferece de verdade. `ModelCatalog` guarda só o que o serviço não informa.

| Backend | Lista | Níveis | Nível padrão |
|---|---|---|---|
| Claude API | serviço | serviço | tabela |
| OpenAI API | serviço | tabela | tabela |
| Gemini API | serviço | tabela | tabela |
| Claude Agent | pedido `initialize`, sem enviar mensagem | serviço | tabela |
| Codex | `model/list` | serviço | serviço ou a configuração da pessoa |
| Antigravity | opções da sessão | sessão, um modelo por vez | sessão |
| Apple | um modelo | não tem | — |

**Sem resposta do serviço**, as APIs e o Claude Agent mostram uma lista embutida. Codex e Antigravity ficam só com o padrão da conta. O Antigravity tem 10 segundos para dizer os níveis; os modelos que faltarem aparecem sem controle.

**Ordem:** os modelos atuais primeiro, do mais capaz ao mais simples. Os de gerações anteriores vêm depois, com `isPrevious`.

**Automático** é não ter nível salvo: o Nocthly não envia nada e o serviço usa o padrão do modelo. No Codex e no Antigravity o último nível fica na conversa, então voltar ao automático em uma conversa aberta envia o padrão.

**Nível salvo:** um por modelo, em `ai.efforts`, porque as escalas não se comparam. Se o modelo não aceita mais o nível, vai o mais próximo abaixo, ou o mais leve. Modelo desconhecido não tem controle e não recebe nível. `quick` ignora o nível: o limite de texto é pequeno e o raciocínio poderia consumi-lo. Em `xhigh` e `max`, as APIs recebem limite de 64 mil tokens.

**Escolher:** `NModelPicker` mostra os fabricantes pela marca, os modelos do escolhido e os níveis do modelo. Quem ainda não está pronto fica apagado e leva a Ajustes. Com assinatura e chave de API prontas, a pessoa escolhe entre as duas. Se o que estava em uso deixa de responder, o lugar dos modelos diz isso e oferece conectar, com o outro caminho ao lado. O rosto do Nocthly é o automático. `NModelChip` é o que se vê fechado.

**Não aparecem:**

- modelos desligados, substituídos ou que não conversam (imagem, voz, busca);
- modelos restritos a organizações aprovadas (`daybreak`, `rosalind`, `cyber`);
- cópias com data e atalhos que repetem outro modelo da lista;
- `ultra` e `persistent` do Codex e `ultracode` do Claude: além de pensar mais, mudam o que o agente faz, como abrir outros agentes.
