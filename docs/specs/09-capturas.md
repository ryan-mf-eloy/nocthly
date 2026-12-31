# 09 · Capturas

## Biblioteca

As imagens falam por si: um mosaico de fileiras inteiras (`Mosaic`), por dia, sem legendas. O ponteiro mostra a hora, copiar e "…"; vídeos mostram a duração; um ponto marca o que tem alterações por salvar.

- No cabeçalho, Área, Janela, Tela e Gravar. A última usada vem primeiro (`CaptureStart`).
- A busca lê o texto reconhecido e acende a palavra dentro da imagem (`WordFinder`).
- Arrastar leva o arquivo a outro app. Shift, Command ou o círculo da imagem selecionam várias; uma barra copia, salva em outra pasta ou apaga.
- Só imagens ou só vídeos é um lugar, com a volta no cabeçalho.
- Sem a Gravação de Tela, uma linha com um botão. A tela segue sozinha quando a pessoa libera.

## Captura

Área, janela ou tela, com uma camada escura por monitor, moldura branca fina, lupa e as medidas junto do ponteiro. Janelas sob o ponteiro destacam-se; Espaço alterna área e janela. As janelas do Nocthly nunca aparecem. As dicas somem depois de três capturas.

Uma faixa só: o que capturar, imagem ou vídeo e, no vídeo, a sua voz (com o nível ao vivo), o som do Mac, a contagem e o botão vermelho. O nível do microfone só é lido com a faixa na tela e com a permissão já dada, e nada é gravado.

## Depois da captura

A captura é salva e copiada. O aviso mostra a própria imagem, com anotar, copiar o texto e perguntar ao assistente; sai sozinho em 5 segundos. Com o painel aberto ele aparece dentro do painel, menos na biblioteca, que já mostra a imagem nova. Abrir direto no editor é um ajuste, desligado de fábrica.

## Editor

A imagem ocupa tudo, no painel ou em uma janela. Uma faixa de ferramentas flutua embaixo: selecionar, seta, forma, texto, número, desfoque e corte. Variantes, cor, espessura e preenchimento entram na faixa quando servem à ferramenta em uso, e cada ferramenta lembra o seu último jeito (`EditorMemory`).

- **Pronto** copia, salva e volta. O resto fica em "…". Arrastar para outro app é o ícone da mão, no cabeçalho.
- Fechar nunca pergunta: o que não foi salvo vira rascunho em memória e volta ao abrir. Encerrar o app avisa.
- O documento de anotação é um valor (`AnnotationDocument`) separado do desenho, testável sem tela. O original é preservado até salvar.
- Desfoque e pixelização são aplicados aos pixels na exportação, com intensidade que não permite recuperar o texto. O texto de uma imagem é lido de novo depois de salvar.
- As teclas das ferramentas só valem, e só aparecem, quando o painel tem o teclado.

## Gravação

`SCStream` com `SCRecordingOutput`. Área, janela ou tela; microfone e áudio do sistema; cursor. Durante a gravação, o notch compacto mostra o tempo e um botão de parar.

No fim, o vídeo toca no lugar, com as alças de corte na própria tira de quadros. **Pronto** salva o corte como um vídeo novo; substituir o original pergunta antes. O corte continua se o painel fechar.

## Onde ficam

Na pasta geral do app (`AppSettings.folder(for: .captures)`), que pode estar em um drive, ou em uma pasta própria. Se a pasta só de capturas sumir, vão para a geral; se a geral não estiver disponível, para este Mac (`~/Pictures/Nocthly`), com aviso.

## Ajustes

Pasta (a geral, ou uma só de capturas; ver spec 10), formato da imagem (PNG, JPEG, HEIC), abrir editor, copiar ao capturar, cursor; qualidade, quadros por segundo, áudio e microfone.
