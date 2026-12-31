# 02 · Notch

## Janela

- `NotchPanel`: `NSPanel` com `[.borderless, .nonactivatingPanel]` no inicializador, nível `.mainMenu + 3`, em todos os Spaces e sobre apps em tela cheia.
- O quadro é fixo (canvas de 900 × 740 pt, pendurado no topo) e transparente. Só a forma em SwiftUI anima. A janela nunca muda de tamanho durante a animação.
- O painel nunca pega o teclado por aparecer. Ver **Teclado**, abaixo.
- Fechado: `ignoresMouseEvents = true`, sem monitores de mouse.
- Aberto: cliques fora da forma passam para o app de trás, e o painel continua lá. Fechar ao clicar fora é um ajuste, desligado de fábrica.

## Geometria

`NotchGeometry.resolve` usa `safeAreaInsets.top` e `auxiliaryTopLeft/RightArea`. Sem notch, desenha uma pílula de 190 pt na altura da barra de menus. Recalcula em `didChangeScreenParametersNotification`. Tela: a que tem notch, ou a do ponteiro, conforme ajuste.

## Estados

| Fase | Aparência |
|---|---|
| `disguised` | Exatamente o notch. Em telas sem notch, nada é desenhado |
| `compact` | O notch alarga para os lados: ícone ou onda à esquerda, tempo à direita |
| `peek` | Cartão curto com a logo do serviço ou o ícone do app (`service`, `app`), título, texto e até 3 ações; uma ação com `symbol` aparece como ícone, no canto. Com `Peek.picture`, a própria imagem e as ações como ícones |
| `expanded` | Painel da rota atual |

As regras de transição são puras e vivem em `NotchState`. A camada de janela só envia eventos e anima até `phase`.

Enquanto o macOS pergunta algo ou os Ajustes do Sistema estão abertos por causa de uma permissão, o `compact` mostra o que está sendo pedido (`LiveActivity.permission`) e os avisos esperam: nada cobre a pergunta.

- Atalho principal alterna. Reabrir volta à última tela.
- Esc devolve o teclado; sem ele emprestado, volta um nível e depois fecha.
- Atalho de pânico esconde tudo na hora, sem animação, até a próxima abertura explícita.
- ⌘1 a ⌘8 trocam de aba. ⌘, abre ajustes.

## Teclado

A pessoa continua o que estava fazendo com o painel aberto. Botões, abas, listas e rolagem funcionam pelo ponteiro sem que o cursor de texto saia do app dela.

| Situação | `NotchState.keyboard` |
|---|---|
| Abrir, trocar de aba, aviso, aprovação, reunião | `away`: o teclado é do app da pessoa |
| Clicar num lugar de escrever, selecionar texto para copiar, ou um atalho de escrever com o painel já aberto | `lent`: emprestado ao painel. Esc devolve |
| Abrir o painel por um atalho de escrever: `⌃⌥P` (perguntar), `⌃⌥M` (nota rápida), `⌃⌥V` (copiados) | `opened`: o painel abre com ele. Esc fecha |
| Ajuste "Abrir pronto para digitar", ou VoiceOver ligado | `opened`, em toda abertura |

- O teclado volta sozinho ao enviar, com Esc, ao clicar fora, ao trocar de tela e ao fechar. Não volta por tempo parado: perder letras no meio de um pensamento é pior.
- Lugar de escrever é uma zona marcada com `.keyboardZone()`, que os campos de `NocthlyDesign` já têm. Um campo só mostra o cursor quando o painel tem o teclado (`\.nHasKeyboard`).
- Quem envia algo chama `notch.returnKeyboard()`. Quem quer abrir para escrever chama `notch.write(in:)`.
- O app anterior nunca deixa de ser o app ativo. O teclado volta por uma janela de 1 ponto que o recebe e sai, para o painel não piscar.
- Aprovações e avisos funcionam por clique. A tecla Return só vale quando o painel tem o teclado.

## Gestos

Com o painel aberto, dois dedos no trackpad:

| Gesto | O que faz |
|---|---|
| Para os lados | Próxima aba ou anterior. Numa tela de detalhe, para a direita volta |
| Para cima | Fecha. Num aviso, dispensa |
| Pinça | Fecha. Sobre uma imagem que se amplia (`TakesFingers`), é dela |

O conteúdo acompanha os dedos, o trackpad dá um toque quando já é o bastante, e soltar antes disso desfaz. Uma lista que rola naquela direção fica com o gesto. O primeiro uso não fecha por gesto. A lógica é pura (`PanelSwipe`), e `NScreen` registra sozinho a volta de cada tela de detalhe.

## Atividades

Com o notch fechado, uma de cada vez, a mais importante: permissão, gravação, reunião, assistente ou resposta sobre uma reunião, o que está tocando. Sem nenhuma, só o disfarce, que não gasta nada. Só a gravação e o que está tocando aceitam cliques com o notch fechado: um para, o outro abre o player.

## Atalhos globais

KeyboardShortcuts 3.x. Padrões: abrir ou fechar `⌃⌥N`, perguntar `⌃⌥P`, pânico `⌃⌥⌘N`, screenshot de área `⌃⌥4`, gravar `⌃⌥5`, nota rápida `⌃⌥M`, copiados `⌃⌥V`, tocando agora `⌃⌥K`. Todos configuráveis e removíveis. Se uma versão nova traz um atalho que a pessoa já deu a outra ação, o dela fica e o novo nasce vazio.

## Tamanhos

Toda tela tem **680 pt** de largura, então trocar de aba não mexe nas laterais nem no cabeçalho. Só a altura muda.

| Tela | Altura inicial |
|---|---|
| início | 216 |
| tocando agora | 260 |
| primeiro uso | 310 |
| demais | 440 |

Uma tela pede outra altura com `NotchModel.fitPanel(height:)`, de 140 a 580 pt, e o painel cresce ou encolhe com mola. Ao trocar de aba ou fechar, volta à altura inicial.

A faixa do topo, na altura do notch, só recebe conteúdo dos lados: o nome da tela ou a volta à esquerda, ações à direita. A navegação é uma pílula flutuante abaixo do painel: só ícones, e o da tela aberta mostra também o nome. Ao lado dela, sempre à vista, o botão que fecha o painel, ou o que o prende quando clicar fora o fecha. Nos Ajustes há também o de encerrar o app, e a pílula continua no centro.
