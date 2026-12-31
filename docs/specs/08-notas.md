# 08 · Notas

## A tela

Os nomes das notas à esquerda, a nota à direita, na mesma superfície, com um fio entre as duas. Cada nome ocupa uma linha, com a hora quieta ("agora", "3 h", "ontem", "seg", "14 jan"). Fixadas primeiro, com uma marca pequena.

- **A lista dobra** pelo ícone à esquerda, ⌘0 ou ⌃⌘S, e o app lembra da escolha. Três casos a escondem ou mostram só por um tempo, sem mudar a escolha: uma nota aberta de outra tela aparece sozinha; o clique em um texto largo (tabela com 3 colunas ou mais, código comprido) dobra a lista uma vez por nota; a busca mostra o que achou.
- **Nota nova** é uma página em branco com o teclado (⌘N ou "+"). A primeira linha, se for curta, vira o título. Sem nenhuma nota, a tela já é essa página, e ela só é guardada quando tem texto.
- **Salvar** acontece 400 ms após parar de digitar e ao fechar, sem aviso. Só a falha aparece, com "Tentar de novo".
- **Busca** no cabeçalho, em títulos e texto, com o trecho aceso. A última linha oferece criar a nota com o que foi digitado, se nenhuma tem esse título.
- **"…"** guarda o raro: fixar, buscar na nota, desfazer e refazer, perguntar ao assistente, copiar em Markdown, pasta espelhada, enviar para um serviço conectado e apagar (com desfazer por 6 s). Enviar deixa o pedido escrito no assistente, com a nota como contexto: a pessoa lê, envia e aprova a escrita como em qualquer outra ação.
- **Links** `[[Título]]` abrem a nota com o movimento de página e um caminho de volta com o nome de onde a pessoa veio. Link para nota que não existe cria a nota.

## Editor

`NSTextView` com TextKit 2 e Markdown como texto salvo. As marcas só aparecem na linha em que o cursor está; nas outras somem sem ocupar espaço. Depois de um clique, a linha abre após 220 ms, para o duplo clique achar a palavra. Selecionar não abre linhas.

- Ao vivo: títulos, negrito, itálico, riscado, código, blocos de código com cor, citação com barra fina, listas, tarefas com um círculo que se desenha ao marcar, links, imagens, tabelas com fios, divisória.
- **Formatar**: a tira aparece perto do texto selecionado, 160 ms depois, dentro do painel: negrito, itálico, link, tamanho, lista e o rosto (IA). Não existe barra fixa.
- Menu `/`: título 1 a 3, lista, lista numerada, tarefas, citação, código, divisória, imagem, tabela, data, link para nota e ações de IA.
- Digitar: Enter continua a lista e sai dela se vazia; Tab e Shift-Tab mudam o nível; pares automáticos de `**`, `` ` ``, `[`; colar URL sobre seleção vira link; colar imagem anexa.
- Atalhos: ⌘B, ⌘I, ⌘E (código), ⌘K (link), ⌘⇧X (riscado), ⌘⇧L (tarefas), ⌘F, ⌘Z.
- O estilo é recalculado só nas linhas alteradas, mais a que o cursor deixou e a que ele abriu. Alvo: 4 ms por tecla em uma nota de 100 mil caracteres.
- Uma largura nova, como em cada quadro enquanto a lista dobra, só refaz as linhas com imagem e as tabelas que passam a caber ou deixam de caber.
- O fim de uma nota de 40 mil caracteres ou mais é primeiro uma estimativa. O resto é medido em pedaços de 4 mil, entre uma tecla e outra, sem mover o que está à vista, e o fim passa a ser o exato.

## IA na nota

O rosto, na tira da seleção ou no cabeçalho (⌘J), abre um campo e os pedidos comuns: melhorar, encurtar, corrigir, continuar, resumir, extrair tarefas, traduzir. Vale para o trecho selecionado ou para a nota toda.

- Enquanto a IA escreve, uma luz passa pelo texto, e a tira mostra as últimas palavras e o botão de parar. Parar põe abaixo o que já foi escrito.
- O resultado entra no lugar, em um passo de desfazer, com "Manter" e "Desfazer" (Tab e Esc quando o teclado está no texto), escrever de novo e manter os dois. **Nada é salvo com a mudança até a pessoa manter.** Continuar a escrever mantém; ⌘Z desfaz. Sair do app sem responder deixa o original.
- Se a pessoa escreveu na nota enquanto isso, o texto espera por "Inserir" ou "Substituir".
- Trocar de nota ou fechar o painel não interrompe: o texto termina e a pergunta continua lá na volta.
- Se uma reescrita perdeu mais da metade do texto, a tira avisa.
- Em nota vazia não há o que comparar: o texto entra e é salvo.

## Guardar

No banco (`note`), com busca própria. Apagar uma nota refaz o índice, para que as palavras dela não fiquem no arquivo (spec 07). A nota de uma reunião nasce no projeto em que a reunião está naquele momento, na mesma transação.

## O evento da nota

Uma nota começada durante uma reunião da agenda (com outras pessoas ou link, e só uma naquela hora) fica com esse evento, uma vez. Acima do texto aparece a marca com o nome dele, que troca ou tira. Uma nota solta só tem o contorno tracejado entre os botões, em dias com eventos. A escolha da pessoa vale mais que a do app, que não pensa de novo. A nota que veio de uma reunião mostra a reunião, e o evento é o dela; se a reunião for apagada, a nota fica com o evento.

## Espelho em pasta

Opcional. Cada nota vira `<título>.md` com `nocthly_id` no cabeçalho YAML. Mudança externa mais nova que a nota atualiza o app; se os dois lados mudaram, o app guarda a versão externa como nota nova com "(conflito)". O app nunca apaga arquivo que não criou.
