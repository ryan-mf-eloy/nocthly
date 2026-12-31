# 07 · Reuniões

## Fluxo

1. **Detecção.** `MeetingDetector` dorme até um processo ou dispositivo começar ou parar de usar áudio, ou um app abrir. Só relê a cada 3 s, por causa das asserções de energia dos navegadores, enquanto há uma chamada ou um app com o microfone. Fica ligado com "perceber reuniões" ou com "fechar quando uma chamada começar". Ao começar uma chamada: aviso "Reunião no Zoom. Assistir?".
2. **Consentimento.** Em cada reunião, a pessoa confirma que avisou os participantes. O app nunca começa sozinho e nunca lembra da resposta (ver "Telas").
3. **Escuta.** Microfone é `me`; o áudio do app da reunião é `others`.
4. **Ao vivo.** Transcrição, insights e avisos de chamado. Fechado, o notch mostra onda e tempo.
5. **Fim.** A pessoa encerra ou a chamada acaba. O app gera resumo, decisões e tarefas, e cria uma nota se ligado.

## Áudio

- Outros: `CATapDescription` com os processos do app (principal e auxiliares), dispositivo agregado privado e IOProc fora da thread principal. Sem app definido, todo o sistema menos o Nocthly.
- Eu: `AVAudioEngine`, sem processamento de voz (ele abaixa o som dos outros apps).
- Ordem: abrir o microfone, esperar a rota estabilizar, criar o tap. Refazer o tap quando a saída, a taxa ou os processos mudarem.
- **Permissão do áudio do sistema.** Só um tap que começa faz o macOS perguntar. Se ninguém responder em um minuto, o Core Audio para de funcionar no processo que começou o tap. Por isso quem pergunta é uma segunda cópia do executável (`--check-system-audio`), que não abre nada e sai com a resposta. O macOS a trata como o próprio app. A mesma cópia confere o estado depois.
- Som de outro app chegando é a melhor prova de que a permissão existe. Se ela for dada no meio da reunião, o tap é refeito.
- Silêncio total por 10 s com o app tocando áudio indica permissão negada: mostrar aviso com botão para os Ajustes.
- O áudio é descartado, salvo se a pessoa ligar "guardar áudio".

## Transcrição

- `apple`: um `SpeechAnalyzer` com `SpeechTranscriber` por fonte, resultados voláteis e finais, modelos por `AssetInventory`. Se o idioma não for suportado, `DictationTranscriber`.
- `multilingual`: FluidAudio, para reuniões que misturam idiomas e para separar falantes. Baixa na primeira vez, com tamanho e licença à vista.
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

- Sob demanda, ou automático quando ligado: a janela da reunião, a cada 5 s, guardada só se mudou de verdade (hash perceptual).
- Só o que **os outros** compartilham. Quando a própria pessoa compartilha, nada é capturado: a tela inteira dela pode mostrar o que não é da reunião.
- OCR pelo Vision. A imagem entra na linha do tempo e no contexto do agente.

## Perguntar à reunião

Durante e depois: um campo responde com base na transcrição, imagens e conexões, sempre citando o minuto.

## Telas

- **Lista.** Um assunto em cima: a reunião em andamento, a chamada percebida ou o próximo evento, com a hora grande e quanto falta. "Entrar" abre o link com a logo do serviço. Os outros eventos do dia ficam pendurados em uma linha do tempo; clicar em um traz ele para cima. Depois do último evento de hoje, vale amanhã. Embaixo, as reuniões anteriores em uma linha cada: quando, título, pessoas e um número (tarefas abertas, senão decisões, senão duração). A busca olha títulos e transcrições e mostra o trecho. Sem acesso ao Calendário, o pedido aparece no lugar do evento.
- **Consentimento.** Uma tela: o som de quem é ouvido, com o estado real da permissão e o pedido do macOS no clique; para onde vão o áudio, o texto e as imagens; a mensagem para o chat, que se copia com um clique, em pt ou en; e um botão só, "Avisei a todos, começar". O clique nele é a confirmação: não há tecla nem botão padrão que o acione. A escolha das imagens vale só para aquela reunião, e a mensagem muda com ela.
- **Ao vivo.** À esquerda, a transcrição por pessoa, com o nome de quem usa o app aceso quando é dito. À direita, o que chegou por último: "Diga assim", grande, com as fontes, ou a resposta ao que a pessoa perguntou. Dispensar guarda no histórico, atrás do relógio. Abaixo, tarefas, decisões e perguntas, da mais nova para a mais antiga. Preparar, baixar, falhar e encerrar são estados desta tela.
- **Imagens.** As três últimas em pilha, quantas são e o estado. Um clique abre a tira; outro, a imagem inteira. Apagar espera o tempo de desfazer. Desligar vale só para a reunião; ligar depois de ter avisado sem elas oferece um segundo aviso para o chat. "Guardar imagem agora" fica no "…".
- **Anterior.** Resumo primeiro, tarefas e decisões ao lado. Transcrição e imagens trocam no mesmo lugar. O resumo se edita no lugar e se salva sozinho. Seções do resumo que repetem por inteiro as tarefas ou decisões ao lado não aparecem na leitura; continuam na cópia e na nota.
- **Tirar da lista** uma tarefa ou decisão grava ela como concluída, porque o repositório ainda não apaga insights.

