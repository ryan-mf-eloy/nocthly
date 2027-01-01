# 07 · Reuniões

## Fluxo

1. **Detecção.** `MeetingDetector` dorme até um processo ou dispositivo começar ou parar de usar áudio, ou um app abrir. Só relê a cada 3 s, por causa das asserções de energia dos navegadores, enquanto há uma chamada ou um app com o microfone. Fica ligado com "Avisar das reuniões" ou com "fechar quando uma chamada começar". Ao começar uma chamada, um aviso (ver "Aviso de chamada").
2. **Consentimento.** Em cada reunião, a pessoa confirma que avisou os participantes. O app nunca começa sozinho e nunca lembra da resposta (ver "Telas").
3. **Escuta.** Microfone é `me`; o áudio do app da reunião é `others`.
4. **Ao vivo.** Transcrição, insights e avisos de chamado. Fechado, o notch mostra a logo do serviço, a onda e o tempo.
5. **Fim.** A pessoa encerra ou a chamada acaba. O app gera resumo, decisões e tarefas, e cria uma nota se ligado.

## Aviso de chamada

"Reunião no Zoom", com a logo do serviço, o título da chamada ou a pergunta "Quer que o Nocthly acompanhe?", e "Acompanhar". Sai sozinho em 20 s.

**De quem é a chamada** (`MeetingControlling.details(of:)`, `CallMark`). A logo colorida do serviço, quando ele tem uma. Senão, o ícone do app instalado: FaceTime, Webex. No navegador o detector só sabe o serviço quando pode ler o nome das janelas (permissão de Gravação de Tela). Sem ela, a agenda é consultada, e o aviso espera por ela até 1 s: o link do evento daquela hora diz se é Meet, Zoom ou Teams. O que chega depois disso corrige a marca e o nome em tudo que ainda vai aparecer, e conta para saber se a chamada é a mesma. Sem evento com link de chamada, fica o ícone do navegador. A mesma marca vale no notch fechado, na lista, no consentimento e na reunião.

**A mesma chamada** (`CallHistory`). O aviso que apareceu não volta, tenha sido lido, fechado, ignorado, respondido ou saído sozinho. De uma chamada se conhece sempre o app, às vezes o título (com Gravação de Tela) e às vezes o evento:

| O que se sabe | É a mesma? |
|---|---|
| O mesmo evento da agenda | Sim, até trocando o navegador pelo app |
| Outro app | Não |
| Os dois títulos | Só se forem iguais, sem contar acento e maiúscula |
| Falta um dos títulos | Sim, a não ser que agora haja um evento e ele seja outro |
| Uma hora sem ela | Não: a memória acaba. A hora conta do fim da chamada |

O que falta conta a favor de ser a mesma: repetir o aviso incomoda mais do que perder o de duas chamadas seguidas sem título e sem agenda no mesmo app. A lista de reuniões continua oferecendo a chamada, com aviso ou sem. A memória não vai para o disco: abrir o app no meio de uma chamada avisa de novo.

**Quanto avisar** (Ajustes, Reuniões): Sempre, Uma vez por reunião (de fábrica) ou Nunca. O sino cortado do aviso cala os avisos daquele app (`mutedApps`), com desfazer na hora, e os ajustes mostram a lista e devolvem cada um. Nada disso muda o fechar do painel quando uma chamada começa.

## Antes da reunião

"Revisão de lançamento, em 10 min". O notch cresce um pouco, por 6 s, e volta. Não é uma notificação do macOS e não pede resposta: a logo do serviço da chamada (ou a cor da agenda), o título e quanto falta. Com o ponteiro em cima ele fica, e aparece "Entrar" se o evento tem link. O clique abre Reuniões. Some da captura de tela como todo o resto.

**Quando** (Ajustes, Reuniões, "Avisar antes da reunião", `minutesBefore`): 5, 10, 15 ou 30 minutos, um ou vários, ou nunca. De fábrica, 10. Sem agenda conectada não há o que avisar, e a linha dos ajustes leva a Conexões.

**O que conta** (`EventNotices`, puro). Todo evento com hora, de todas as contas, uma vez cada (`CalendarHub`). Ficam de fora os de dia inteiro, os recusados, os das agendas escondidas e os que já começaram. Cada antecedência de um evento é dita uma vez. Um evento que muda de horário é dito de novo. Antecedências que passaram juntas, com o Mac dormindo, viram um aviso só, com os minutos que faltam de verdade. Escolher uma antecedência nova não avisa do que já passou dela.

**Uma espera só** (`EventWatch`). Entre dois avisos existe uma única tarefa dormindo, até o próximo. O plano é refeito quando a agenda ou os ajustes mudam, o Mac acorda, o dia vira, o relógio é acertado ou o painel abre ou fecha. Desligado, nada é lido e nada espera. Antes de avisar, a agenda é lida de novo: um evento cancelado não é anunciado.

**Quando cala.** Espera, e avisa depois se ainda não começou: outra tela do painel aberta, uma reunião acompanhada, uma gravação, o pânico, uma pergunta do macOS, a tela apagada ou bloqueada. Conta como dito: o início ou a lista de reuniões na tela, e a chamada desse mesmo evento já aberta. O foco do macOS não é lido: não há como, sem pedir mais uma permissão.

**Limites.** As contas do Google e do Outlook ligadas direto não avisam o app do que mudou na web. Uma reunião criada ou adiantada por lá só é vista na próxima leitura (as ocasiões acima). As contas do Mac avisam. A memória do que foi dito não vai para o disco: abrir o app de novo nos minutos antes de uma reunião avisa outra vez.

## O evento da reunião

Cada reunião, com a transcrição e a nota dela, fica com um evento da agenda ou solta. O app decide sozinho, e a pessoa muda quando quiser: antes, durante ou depois. **O que ela disse nunca é trocado pelo app**, nem por uma resposta da agenda que chegue depois.

**A regra** (`EventMatcher`). Ficam de fora: dia inteiro, recusados, o que começa em mais de 15 min ou acabou há mais de 30, e o evento com link de outro serviço que não o da chamada, a não ser que o nome seja o mesmo. Os outros somam pontos:

| Sinal | Pontos |
|---|---|
| O mesmo nome, ou quase (semelhança de 0,5) | 6 |
| Link do serviço da chamada | 3 |
| Link, sem dar para saber o serviço da chamada | 1 |
| Outras pessoas. Não vale para uma chamada se o evento é em um lugar físico | 1 |
| Acontecendo agora (desde 5 min antes) | 2 |
| Começou ou começa a menos de 10 min | 1 |
| Aceito | 1 |

Fica com o de mais pontos, a partir de 3. Sem nome, link nem pessoas, não é reunião. Empate, ou menos que isso, deixa a reunião solta: consertar é um clique, e um palpite errado traria o nome e as pessoas de outra. Uma chamada do Zoom durante um evento do Meet é solta.

- O nome e as pessoas vêm do evento. Um nome dado pela pessoa fica.
- Guarda-se uma cópia do evento (nome, horário, agenda e cor), para a reunião dizer de onde veio mesmo que ele seja apagado.
- **A marca** (`NEventMark`) é um entalhe pequeno na cor da agenda. Solta, só o contorno tracejado. Um clique abre os eventos daquele dia, os mais próximos primeiro, e "Fora da agenda". Sem agenda não há marca nenhuma.
- **Do evento para a reunião** (`NEventTrail`). Onde o evento aparece em destaque, no Início e na lista, um botão abre a transcrição e as notas dele, e as quatro últimas da mesma série. Sem nada guardado, o botão não existe.

## Áudio

- Outros: `CATapDescription` com os processos do app (principal e auxiliares), dispositivo agregado privado e IOProc fora da thread principal. Sem app definido, todo o sistema menos o Nocthly.
- **De qual app é um processo** (`ProcessOwner`). Primeiro o que a Apple documenta: o identificador que o Core Audio dá, o app em volta do programa (`SecCodeCopyPath`) e os processos pais (`sysctl`). Isso resolve auxiliares e filhos. O som de uma página no Safari, ou em qualquer app com WebKit, sai de um serviço do sistema que não é filho de ninguém, e só uma função privada (`responsibility_get_pid_responsible_for_pid`) diz de quem ele é: a documentada, `responsible_audit_token`, exige ser cliente do Endpoint Security. Ela é a última a ser consultada. Se um macOS a tirar, esse serviço passa a contar como do Safari, o que pode errar o app.
- Eu: `AVAudioEngine`, sem processamento de voz (ele abaixa o som dos outros apps).
- Ordem: abrir o microfone, esperar a rota estabilizar, criar o tap. Refazer o tap quando a saída, a taxa ou os processos mudarem.
- **Permissão do áudio do sistema.** Só um tap que começa faz o macOS perguntar. Se ninguém responder em um minuto, o Core Audio para de funcionar no processo que começou o tap. Por isso quem pergunta é uma segunda cópia do executável (`--check-system-audio`), que não abre nada e sai com a resposta. O macOS a trata como o próprio app. A mesma cópia confere o estado depois.
- Som de outro app chegando é a melhor prova de que a permissão existe. Se ela for dada no meio da reunião, o tap é refeito.
- Silêncio total por 10 s com o app tocando áudio indica permissão negada: mostrar aviso com botão para os Ajustes.
- O áudio é descartado, salvo se a pessoa ligar "guardar áudio".

## Transcrição

| Motor | Onde | Para quê |
|---|---|---|
| `apple` (de fábrica) | Neste Mac | Um idioma por reunião. Um `SpeechAnalyzer` com `SpeechTranscriber` por fonte, modelos por `AssetInventory`. Idioma que ele não conhece: `DictationTranscriber` |
| `multilingual` | Neste Mac | Reuniões que misturam idiomas, e quem disse o quê. FluidAudio; baixa 864 MB na primeira vez |
| `deepgram` | Nuvem, com a chave da pessoa | Nova-3 |
| `elevenLabs` | Nuvem, com a chave da pessoa | Scribe ao vivo |

### Do som à tela

A palavra aparece enquanto é dita. Nada espera sem motivo:

1. **Captura.** O som é recolhido a cada 40 ms (`AudioPipeline`). A thread de áudio não pode acordar ninguém, então alguém tem de olhar.
2. **Motor.** Na Apple, `fastResults` além de `volatileResults`: a primeira tentativa vem logo e se corrige. No multilíngue, passos de 560 ms, e o texto sai antes de se saber quem falou.
3. **Pausa.** Quando alguém para de falar, `finalize(through:)` pede o texto final na hora, em vez de esperar o motor decidir.
4. **Tela e respostas.** Cada tentativa vai para a tela e para o filtro do chamado assim que chega. O que ainda pode mudar aparece mais claro, na linha onde vai ficar.

**Pronto antes de começar.** Com a tela de consentimento aberta, `warmUp` carrega o modelo (`prepareToAnalyze`), sem ouvir, baixar nem falar com ninguém. Ele fica na memória um pouco depois do fim (`lingering`), para a próxima reunião. No começo, nada espera na fila: o som gravado enquanto o motor carrega fica na `SpeechTape` e é transcrito depois. A agenda é consultada ao lado; só os motores que aceitam nomes esperam por ela, e no máximo 300 ms.

`nocthly-hear` mede isso no Mac: uma voz do sistema fala, o motor ouve na velocidade real, e o programa diz o tempo até o primeiro texto, o atraso típico e o tempo até o final. O CI imprime os números e nunca falha por causa deles.

### O idioma

É da reunião, escolhido nela: no consentimento e, ao vivo, nas duas letras ao lado da onda. Começa com o último usado (`meetings.lastLocale`), e escolher outro passa a ser o último. Fica guardado na reunião, e o resumo é escrito nele. Sem nenhuma escolha ainda, vale o do ditado.

| Motor | O que muda |
|---|---|
| `apple` | Um idioma. O modelo do novo é baixado se faltar, com a porcentagem no lugar |
| `multilingual` | Nada a escolher: "Qualquer idioma" |
| `deepgram`, `elevenLabs` | O idioma principal. A conexão é refeita |

**Trocar no meio** (`TranscriptionSession.change`). O motor novo fica pronto enquanto o antigo ainda ouve. Só então os dois lados trocam, e o som que ninguém confirmou é lido de novo na `SpeechTape` pelo novo: nada do que foi dito se perde. O que já estava escrito não muda. Se o novo não puder, o antigo continua e um aviso diz isso por 10 s.

### Na nuvem

Opcional e desligada de fábrica. A pessoa cola a chave uma vez; ela é testada com uma conexão sem som, e só então o motor muda. Fica nas Chaves do macOS e só vai no cabeçalho da conexão.

- Uma conexão por fonte, com PCM de 16 kHz, resultados parciais e finais, o idioma da reunião e os nomes da agenda como vocabulário.
- **Falhou, o Mac assume.** Se a rede cair, a conexão é refeita. Se não voltar, ou se o serviço recusar a chave ou o crédito, o motor da Apple continua daquele ponto até o fim, e a tela diz isso. O som que ninguém confirmou fica na `SpeechTape` e é transcrito pelo Mac. O modelo da Apple é baixado no começo da reunião, enquanto há conexão.
- Uma reunião só usa o serviço que estava escrito no consentimento. Trocar o ajuste, ou continuar depois de uma falha, nunca manda o som para outro lugar.
- **O que cada um guarda.** À Deepgram, o Nocthly pede `mip_opt_out` (o som só existe pelo tempo do pedido) e `redact_usage`. A ElevenLabs só aceita não guardar (`enable_logging=false`) de contas Enterprise; por isso o app diz que ela pode guardar.
- O ditado nunca usa a nuvem (spec 05).

- Eco: se o mesmo texto aparece em `me` e `others` com menos de 2 s de diferença e semelhança acima de 80%, vale o de `others`.

## Chamado

1. **Filtro barato** em cada trecho de `others`, inclusive volátil: nome e apelidos com tolerância a erro de transcrição (distância de edição proporcional ao tamanho), sem acento e sem diferenciar maiúsculas.
2. **Confirmação** no trecho final com os 30 s anteriores: "a pessoa foi chamada e espera resposta?". Usa a finalidade `quick`; sem modelo, vale nome junto de pergunta.
3. **Resposta**: o agente busca em notas, reuniões e conexões, só com ferramentas de leitura, e escreve até 3 frases com as fontes.
4. **Aviso** no notch com a pergunta e a sugestão. Intervalo mínimo de 20 s entre avisos do mesmo assunto.

Sem nome cadastrado, o recurso não funciona. Por isso, ao começar uma reunião sem nome nos Ajustes, entra o nome da conta do Mac, que a pessoa pode trocar lá.

## Insights

A cada 60 s com ao menos 400 caracteres novos, ou no fim: decisões, tarefas com responsável, perguntas em aberto e fatos. O modelo devolve JSON validado e recebe os insights existentes para não repetir. Tarefas vão para Lembretes com um clique.

## Imagens da tela

Automáticas de fábrica, uma por slide ou mudança de verdade. Só o que **os outros** compartilham: nunca a tela da própria pessoa, nunca a mesa inteira, nunca uma parede de rostos. Na dúvida, nada é guardado.

| Estado | Quando |
|---|---|
| `taking` | A janela da reunião mostra uma tela compartilhada |
| `waiting` | Ninguém compartilha, ou quem compartilha é a pessoa |
| `paused` | Janela minimizada, em outro Space, atrás de outra aba, ou coberta e sem redesenhar |
| `off` | Desligado nos ajustes ou só nesta reunião (`setSnapshots(false)`; mudar o ajuste depois vale mais) |
| `notAllowed` | Sem permissão de tela. Em silêncio: nada pede a permissão sozinho, e volta quando ela chegar |

O aviso de falha só aparece se as imagens já funcionavam nesta reunião.

**Como a tela é separada dos rostos** (`ScreenWatcher`), do mais barato ao mais caro:

1. **Janela.** Pelo título: reunião, tela compartilhada ou outro lugar do app (chat, agenda), que não conta. A barra que o Zoom, o Teams e os navegadores mostram para quem compartilha encerra ali: nada é capturado.
2. **Olhada.** A cada 5 s, só ouvindo, a janela reduzida a 800 pixels de largura, em tons de cinza (cerca de 10 ms de conta). O fundo do app separa a janela em retângulos: uma tela compartilhada é o único grande, com bordas retas; pessoas são vários do mesmo tamanho.
3. **Parada e desenhada.** Entre duas olhadas a área quase não muda, tem mais de metade em dois tons e bordas nítidas. Câmeras têm todos os tons e nunca param.
4. **Texto.** Só para uma imagem nova que passou por tudo: ao menos 6 palavras que não sejam nomes nem botões. "Fulano está apresentando" facilita; "você está apresentando" recusa.

- No navegador, só conta a página que tem o nome da reunião como uma parte inteira do título. No Discord e no Slack a chamada tem o nome do canal, e a janela com as mensagens também: ela não é a chamada.
- Guarda só a área compartilhada; sem bordas claras, a janela inteira, e só se o app disser que alguém apresenta.
- O minuto é o da primeira vez que a imagem apareceu, não o de quando foi salva.
- Cada imagem vista fica na memória até o fim da reunião: voltar a um slide não repete, e uma apagada não volta.
- **O que escapa:** slide só com um título ou uma foto, sem o app dizer quem apresenta; vídeo; tela que ocupa a janela toda sem nada em volta; celular compartilhado sem essa frase; app em outro idioma que não português, inglês ou espanhol (perde a frase de quem apresenta, não o resto).
- **A própria tela, em outros idiomas.** O macOS não tem como dizer a um app que a pessoa compartilha a tela em outro: só o texto diz. As frases "você está apresentando" e "parar de compartilhar" e a barra do navegador são reconhecidas também em francês, alemão, italiano, holandês, polonês, sueco, turco, russo, japonês, coreano e chinês, como o Google Meet e o Chromium as escrevem. As do Zoom e do Teams nesses idiomas não foram confirmadas.
- **O que pode entrar:** o rosto de quem apresenta por cima do próprio slide; um painel largo de texto ao lado das câmeras, como um quadro ou as anotações da reunião.
- Sob demanda (`takeShot`) vale tudo o que está na janela, ou a tela quando a pessoa compartilha: ela pediu.
- OCR pelo Vision. A imagem entra na linha do tempo, no resumo, nos insights e no contexto do agente.

## Se o Mac cair no meio

Cada fala vai para o banco assim que fica pronta, e o que ainda não é final fica em `unfinished.json`, na pasta da reunião. Na próxima abertura, `recover()` fecha a reunião na hora da última fala, faz o resumo e a nota. Uma sem nenhuma fala some.

- App que fecha ou trava: nada do que foi escrito se perde.
- Mac sem energia: com `synchronous = FULL` e `fullfsync`, cada escrita só termina quando está no disco. Perde-se no máximo a fala em curso. O SQLite avisa que, com menos, as últimas escritas "podem voltar atrás depois de uma falta de energia".

## Guardar por quanto tempo, apagar e levar

- **Prazo** (`meetings.keepsDays`, 0 = para sempre, de fábrica). Reuniões terminadas há mais dias somem com transcrição e imagens, como se a pessoa as apagasse. As notas e o que está na pasta da pessoa ficam. É visto a cada passada do `MeetingExporter` (ao abrir, quando uma reunião muda, quando o Mac acorda), sem relógio. A passada escreve antes de apagar, e uma reunião que a pasta ainda não aceitou (drive desligado) espera por ela.
- **Apagado é apagado.** O índice de busca do SQLite guarda as palavras do que foi apagado até se refazer. Por isso ele é refeito a cada reunião ou nota apagada, e uma vez nos bancos antigos. A opção `secure-delete` do FTS5 faria isso sozinha, mas os autores ainda corrigiam resultados errados nela em novembro de 2026. Custo medido: 0,4 s com 5 mil notas, 0,5 s com 60 mil falas, 3 s com 300 mil, fora da tela. Palavras trocadas em uma nota que continua existindo ficam no índice até a próxima apagada.
- **Fechar o app** no tempo de desfazer termina de apagar (`MeetingsDesk.finishWork`).
- **Exportar tudo** (`DataExporter`): uma pasta nova no lugar escolhido, com Markdown e imagens para ler e JSON completo de reuniões, notas, conversas, copiados, projetos, capturas e conexões. Sem chaves, e sem endereço nem comando das conexões. Enquanto escreve, a pasta se chama "(incompleto)", e é assim que fica se o app fechar no meio. Se falhar, não sobra nada.

## Pasta e projeto

Ao terminar, cada reunião ganha uma pasta com imagens, notas e transcrição. As que já tinham terminado quando o app começou a escrever só vão se a pessoa pedir: escolhendo uma pasta, ou desligando e ligando "Arquivos das reuniões" em Onde guardar. Ver "Onde guardar" na spec 10. O projeto da reunião, e como ele é escolhido sem perguntar, está na spec 14.

## Perguntar à reunião

Durante e depois: um campo responde com base na transcrição, imagens e conexões, sempre citando o minuto.

**A resposta não depende da tela.** Ela continua com o painel fechado ou em outra tela, porque quem a guarda é o `MeetingsDesk`, e não a tela. Só o botão de parar, apagar a reunião ou fechar o app a interrompem, e o que já foi escrito fica. Enquanto isso o notch fechado mostra o rosto pensando: na atividade `answering`, ou no lugar da onda se há uma reunião em andamento. Quando termina longe dos olhos, um aviso traz o começo da resposta (até 320 letras, sem títulos nem listas) e "Ver na reunião" abre a reunião nela, mesmo que outra pergunta tenha vindo depois. Se falhou, o aviso diz por quê. Abrir a reunião por outro caminho também tira o aviso.

As perguntas das 8 últimas reuniões abertas ficam na memória. Uma com resposta a caminho ou com um rascunho no campo nunca é a que sai.

## Convites

Vale para o evento em destaque no Início e na lista de reuniões, e vem de todas as contas (spec 06, Agendas).

- Um convite mostra três entalhes pequenos: vou, talvez, não vou. O clique é a aprovação. A resposta aparece na hora, ocupa a linha em palavras, e segue para a agenda que pode dá-la; clicar nela mostra as outras duas. Nada abre só com o ponteiro em cima, para ninguém responder sem querer.
- Se não chegar, volta o que era e uma frase diz por quê, no lugar das pessoas.
- Quem não respondeu tem o traço da linha do tempo tracejado. Recusado some da agenda; o recusado aqui fica dois minutos, para dar tempo de mudar.
- Convite que só existe na conta do Mac mostra "Responder", que abre o app Calendário.

## Telas

- **Lista.** Um assunto em cima: a reunião em andamento, a chamada percebida, com a marca do serviço, ou o próximo evento, com a hora grande e quanto falta. "Entrar" abre o link com a logo do serviço. Os outros eventos do dia ficam pendurados em uma linha do tempo; clicar em um traz ele para cima. Depois do último evento de hoje, vale amanhã. Embaixo, as reuniões anteriores em uma linha cada: quando, a marca do evento (se alguma da lista tem), título, pessoas e um número (tarefas abertas, senão decisões, senão duração). A busca olha títulos e transcrições e mostra o trecho. Sem acesso ao Calendário e sem outra conta, o pedido aparece no lugar do evento.
- **Agenda.** A mesma tela em quatro visões, que trocam no lugar e ficam para a próxima vez: **Próximas** (acima), **Dia**, **Semana** e **Mês**. Setas vão e voltam no tempo, "Hoje" volta. Dia e Semana são uma grade de horas com os eventos do tamanho que têm, lado a lado quando coincidem, e a linha de agora; o dia inteiro fica em cima. Mês mostra os dias com os eventos na cor da agenda e quantos faltam. Um clique em um evento mostra de que se trata, com "Entrar" e a resposta ao convite; em um dia do mês ou da semana, abre o dia. Só pergunta às contas o período à vista. As reuniões anteriores ficam em Próximas.
- **Consentimento.** Uma tela: o som de quem é ouvido, com o estado real da permissão e o pedido do macOS no clique; para onde vão o áudio, o texto e as imagens, com o nome do serviço quando o áudio sai do Mac; a mensagem para o chat, que se copia com um clique, em pt ou en; e um botão só, "Avisei a todos, começar". Abaixo do título, o idioma, o evento e o projeto, já escolhidos. O clique nele é a confirmação: não há tecla nem botão padrão que o acione. A escolha das imagens vale só para aquela reunião, e a mensagem muda com ela.
- **Ao vivo.** À esquerda, a transcrição por pessoa, com o nome de quem usa o app aceso quando é dito. À direita, o que chegou por último: "Diga assim", grande, com as fontes, ou a resposta ao que a pessoa perguntou. Dispensar guarda no histórico, atrás do relógio. Abaixo, tarefas, decisões e perguntas, da mais nova para a mais antiga. Preparar, baixar, falhar e encerrar são estados desta tela.
- **Imagens.** As três últimas em pilha, quantas são e o estado. Um clique abre a tira; outro, a imagem inteira. Apagar espera o tempo de desfazer. Desligar vale só para a reunião; ligar depois de ter avisado sem elas oferece um segundo aviso para o chat. "Guardar imagem agora" fica no "…".
- **Anterior.** Resumo primeiro, tarefas e decisões ao lado. O evento fica na linha da data. Transcrição e imagens trocam no mesmo lugar. O resumo se edita no lugar e se salva sozinho. Seções do resumo que repetem por inteiro as tarefas ou decisões ao lado não aparecem na leitura; continuam na cópia e na nota.
- **Tirar da lista** apaga a tarefa ou a decisão, com desfazer. A reunião em curso não a encontra de novo.

