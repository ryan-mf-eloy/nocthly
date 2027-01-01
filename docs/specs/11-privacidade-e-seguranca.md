# 11 · Privacidade e segurança

A versão para quem usa o app: [PRIVACIDADE.md](../PRIVACIDADE.md) e [PRIVACY.md](../PRIVACY.md). Mude junto.

## O que sai do Mac

| Dado | Para onde | Quando |
|---|---|---|
| Mensagens e contexto do assistente | Provedor escolhido | Ao enviar |
| A transcrição inteira, com título e convidados | Provedor escolhido | No fim de toda reunião, para o resumo. Só não sai com o modelo da Apple |
| Trechos da transcrição | Provedor escolhido | Insights e chamados, se ligados, e perguntas sobre a reunião |
| Trechos de notas, outras reuniões e conexões | Provedor escolhido | Quando a resposta precisa, também a que é sugerida sozinha em um chamado |
| O áudio das reuniões, e os nomes de quem participa para acertar a grafia | Deepgram ou ElevenLabs | Só se a pessoa escolher esse motor, com a própria chave. O consentimento de cada reunião diz qual. Ver spec 07 |
| Nome, o que a pessoa faz, preferências, jargões e memórias | Provedor escolhido | Em toda conversa e resposta de reunião, até o teto da spec 05. As memórias, só com a memória ligada. O que é de um projeto, só nele |
| Títulos do conhecimento e os trechos encontrados | Provedor escolhido | Os títulos, sempre que há algum; os trechos, quando o assistente busca |
| O nome e a descrição das skills ligadas, e as instruções da que for usada | Provedor escolhido | Em toda conversa; as instruções, quando o assistente lê a skill |
| O conteúdo do que a pessoa citou com "@" | Provedor escolhido | Ao enviar. Ver spec 05 |
| Imagens | Provedor escolhido | Só se anexadas ou se a captura da reunião estiver ligada |
| Arquivos anexados a uma pergunta | Provedor escolhido | Ao enviar. PDF inteiro para Claude, OpenAI e Gemini; áudio e vídeo inteiros só para o Gemini; o resto, como texto e imagens lidos no Mac. Ver spec 05 |
| Reuniões, capturas e notas em arquivos | A nuvem do drive, pelo app dele | Só se a pessoa escolher uma pasta em um drive |
| Chamadas de ferramentas | Servidor MCP | Quando o agente usa a ferramenta |
| O endereço de um link copiado, sem códigos de rastreio | O próprio site do link | Só com o histórico e a prévia ligados, com o link na tela. Ver spec 13 |
| Pedidos de eventos e respostas a convites | Google ou Microsoft | Só para as agendas em que a pessoa entrou direto; as respostas, só no clique dela. Ver spec 06 |
| O que a pessoa fez em um cartão | O serviço da conexão e, na mensagem seguinte, o provedor escolhido | Só depois da confirmação dela. Ver spec 06 |
| Pedido da capa da faixa | Servidor de imagens do Spotify (`i.scdn.co`) | Só no caminho alternativo do player, com o Spotify tocando. Ver spec 15 |

Os outros pedidos não levam conteúdo da pessoa: a lista de modelos do provedor, as conexões ligadas (ao abrir o app e quando a rede volta, com o login de cada uma, para listar as ferramentas), os modelos de fala (da Apple ou, com o motor multilíngue, da Hugging Face), as imagens nos resultados de um serviço (ver "Superfícies") e a página de versões no GitHub, só no botão "Procurar atualização". Esse pedido diz o nome do app, como o GitHub exige, e não a versão dele nem a do sistema.

De fábrica, nenhum áudio sai do Mac. O que a pessoa dita em um campo nunca sai, nem com um serviço escolhido para as reuniões. O histórico do que foi copiado também não, a não ser na visita ao site de um link, acima, e o que está tocando só no pedido da capa. O assistente não tem ferramenta para nenhum desses dois: um item copiado só vai para a IA quando a pessoa pede naquele item. Não há telemetria, contas nem servidor do Nocthly.

## Segredos

Keychain de início de sessão da pessoa, **um item só** com serviço `app.nocthly`, lido uma vez e mantido na memória enquanto o app está aberto (`SecretVault` no Core, `KeychainDrawer` no `NocthlySystem`).

- **Por que um só:** sem a assinatura da Apple, cada versão é outro app para o macOS, que pergunta à pessoa antes de dar o que a anterior guardou. Ele pergunta por item e por leitura.
- **Quem abre a janela do Mac:** só `SecretVault.open()`, do botão "Continuar" (aviso no notch, Ajustes > Inteligência e Conexões). Qualquer outra leitura falha na hora com `SecretsClosed`, sem janela e sem segurar ninguém.
- **Depois do sim,** o conteúdo passa para um item novo, desta versão, e o antigo só sai quando o novo existe. Por isso "Permitir" basta.
- **Depois do não,** nada é perguntado de novo sozinho, e nada é escrito: gravar sem ter lido apagaria o resto.
- **Itens de antes do cofre,** um por segredo: entram se o Mac os der sem perguntar. Senão ficam onde estão, e saem quando a pessoa entra de novo ou remove a conexão.
- `scripts/ci-keychain.sh` confere isso com duas assinaturas no Mac do CI.

Nunca em ajustes, logs, linha de comando ou erros. Chaves não vão para o ambiente dos CLIs.

As chaves ficam cifradas com a senha da conta, mas **não ficam presas a este Mac**: backups e o Assistente de Migração levam o arquivo do keychain junto. Prender ao Mac exige o keychain de proteção de dados, que o macOS só abre para apps com perfil de provisionamento da Apple, e o Nocthly é distribuído sem um.

## Superfícies

| Superfície | Risco | Defesa |
|---|---|---|
| Conteúdo de reunião, MCP e tela | Injeção de instruções | Marcação como não confiável e aprovação de ações |
| Socket do bridge | Outro processo local usa as ferramentas | Permissão 0600, token de uso único, que acaba com a resposta, verificação do usuário do par |
| Servidor MCP stdio | Executa código | Confirmação explícita do comando ao adicionar |
| Imagens em resultados de ferramentas | Quem escreveu o endereço descobre o IP e a leitura | Só carregam sozinhas dos domínios dos serviços do catálogo; as outras, com um clique |
| Views de MCP Apps | Exfiltração, navegação | CSP, sem persistência, links confirmados |
| Retorno do OAuth | Interceptação | PKCE, `state`, só 127.0.0.1, porta aleatória |
| Banco e capturas | Leitura por outros usuários | Pasta 0700, banco e log 0600 |
| Campo que recebe uma chave | A chave parar onde não deve | A área de transferência só é lida no clique em "Colar", o campo nunca mostra o valor, e uma chave recusada não fica guardada |
| Segunda cópia do executável | Um argumento do app fazer algo que não devia | `--check-system-audio` só cria um tap sem ler o som, responde pelo código de saída e termina antes de existir interface |
| Imagens automáticas | Guardar rostos ou a tela da própria pessoa | Só o que outra pessoa compartilha; na dúvida, nada. Ver spec 07 |
| Histórico do que foi copiado | Guardar uma senha | Desligado de fábrica. Marcas de segredo, apps de senhas, campo de senha com o teclado e formato de segredo barram antes de guardar; o que o app de origem apaga em até 90 s sai. Não é uma garantia, e a tela diz. Ver spec 13 |
| Pasta `Clips` e banco | Leitura por outros usuários, restos depois de apagar | Pasta 0700, arquivos 0600, `secure_delete`; apagar um copiado refaz o índice de busca e esvazia o log |
| Assistente em um projeto | Misturar o que é de um cliente com outro | O alcance é barrado no `ToolHub`, também para os programas de linha de comando. Ver spec 14 |
| O que está tocando | Um caminho que não é público e lê todos os players | Um programa separado, só com a função ligada (vem ligada, e se desliga em Ajustes), que não escreve nada; sem ele, Música e Spotify com a permissão de Automação. Nada é guardado, e o assistente não vê. Ver spec 15 |
| Arquivos anexados | Travar o Mac, buscar algo na rede ou dar ordens ao modelo | Limites de tamanho, abertura e tempo; nada nele é executado nem seguido; o texto vai marcado como não confiável. Pasta `Files` 0700. Ver spec 05 |
| Conhecimento | Um documento com instruções escondidas; ler mais do que a pessoa deu | Os trechos entram como não confiáveis e, depois deles, nem a memória no "Sozinho" grava sem perguntar. Só o que a pessoa apontou é lido: links não são seguidos, e itens ocultos e chaves ficam de fora |
| Memória | Alguém de fora escrever o que o assistente acredita, ou ele guardar algo íntimo | "Pergunta antes" de fábrica. No "Sozinho", só o que a pessoa digitou naquela conversa; segredo, saúde, dinheiro e dados de outros sempre perguntam. Toda gravação aparece, com "Desfazer" |
| Arquivos na pasta da pessoa | Texto de terceiros busca um endereço ao ser aberto | Imagens e HTML desse texto viram texto comum |

## Runtime protegido

Todo app que o CI e o `release.sh` geram tem o runtime protegido da Apple, com ou sem conta de desenvolvedor. As exceções são só três acessos: microfone, calendário e eventos da Apple, para os players. Para os Lembretes a Apple não documenta nenhuma; o roteiro no Mac confere. A validação de bibliotecas fica ligada: o app não carrega código de outros. O framework do player é lido pelo `/usr/bin/perl`, que é da Apple. `scripts/sign-app.sh` recusa código novo que ninguém assina e qualquer biblioteca de fora.

## Permissões do macOS

Microfone, áudio do sistema, gravação de tela, calendário, lembretes, o drive em que a pessoa escolheu guardar os arquivos, as pastas Mesa, Documentos e Downloads (só para um arquivo anexado ou dado como conhecimento que esteja nelas), a leitura do que outros apps copiam (só com os copiados ligados, e se o macOS perguntar) e, só no caminho oficial do player, Automação do Música, do Spotify, do TV, do QuickTime Player ou do VLC, cada uma pedida quando o recurso é usado. Nenhuma é obrigatória. O guia lê só a posição da janela dos Ajustes do Sistema, que é pública: não usa Acessibilidade, não clica por ninguém e some enquanto uma senha é pedida.

## Consentimento em reuniões

Confirmação por reunião, indicador visível para a pessoa, texto de aviso pronto e áudio descartado por padrão. As leis variam por país e **a adequação à LGPD ainda precisa de revisão jurídica**.

## Levar embora

Ajustes > Privacidade > "Exportar tudo" escreve, em uma pasta nova no lugar que a pessoa escolher, as reuniões, notas, conversas, copiados, projetos e o que o assistente sabe, com as skills dela, em Markdown e JSON. Do conhecimento vão a lista e os textos que a pessoa escreveu; arquivos e pastas são dela e continuam onde estão. As chaves nunca vão. Se falhar, nada fica na pasta.

## Apagar

As palavras do que foi apagado saem também do índice de busca. "Tudo" leva ainda o que uma queda deixou de uma gravação. As reuniões podem se apagar sozinhas depois de um prazo escolhido em Ajustes > Reuniões; de fábrica, ficam.

Ajustes > Privacidade apaga conversas, reuniões, notas, o que foi copiado, o que o assistente sabe (jargões, memórias, conhecimento e as skills guardadas no Nocthly) ou tudo, com confirmação que diz quantos itens somem. Os projetos só saem em "tudo"; um só se apaga na página dele, e leva junto os jargões, as memórias e o conhecimento que eram só dele. Os arquivos que serviram de conhecimento nunca são apagados. As conversas respondidas por um CLI ficam também na pasta do próprio CLI, que o Nocthly não lê nem apaga; as telas dizem isso. "Tudo" não inclui os ajustes, entre eles o nome, o que a pessoa faz e as preferências, nem as chaves dos provedores, que saem em Inteligência. Os arquivos de capturas e as pastas das reuniões que já estão na pasta da pessoa ficam, também ao apagar uma reunião só: são dela, e podem estar em um drive de outros. O app esquece o que escreveu ali. As cópias das notas saem junto, porque a pasta delas é um espelho.
