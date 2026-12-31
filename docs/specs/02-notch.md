# 02 · Notch

## Janela

- `NotchPanel`: `NSPanel` com `[.borderless, .nonactivatingPanel]` no inicializador, nível `.mainMenu + 3`, em todos os Spaces e sobre apps em tela cheia.
- O quadro é fixo (canvas de 900 × 740 pt, pendurado no topo) e transparente. Só a forma em SwiftUI anima. A janela nunca muda de tamanho durante a animação.
- `canBecomeKey` é verdadeiro para permitir digitar. O app anterior continua ativo.
- Fechado: `ignoresMouseEvents = true`, sem monitores de mouse.
- Aberto: cliques fora da forma passam para trás; o monitor global de clique fecha o painel.

## Geometria

`NotchGeometry.resolve` usa `safeAreaInsets.top` e `auxiliaryTopLeft/RightArea`. Sem notch, desenha uma pílula de 190 pt na altura da barra de menus. Recalcula em `didChangeScreenParametersNotification`. Tela: a que tem notch, ou a do ponteiro, conforme ajuste.

## Estados

| Fase | Aparência |
|---|---|
| `disguised` | Exatamente o notch. Em telas sem notch, nada é desenhado |
| `compact` | O notch alarga para os lados: ícone ou onda à esquerda, tempo à direita |
| `peek` | Cartão curto com título, texto e até 3 ações |
| `expanded` | Painel da rota atual |

As regras de transição são puras e vivem em `NotchState`. A camada de janela só envia eventos e anima até `phase`.

- Atalho principal alterna. Reabrir volta à última tela.
- Esc volta um nível e depois fecha. Clique fora fecha, salvo se fixado ou desligado nos ajustes.
- Atalho de pânico esconde tudo na hora, sem animação, até a próxima abertura explícita.
- ⌘1 a ⌘7 trocam de aba. ⌘, abre ajustes.

## Atalhos globais

KeyboardShortcuts 3.x. Padrões: abrir `⌃⌥N`, pânico `⌃⌥⌘N`, screenshot de área `⌃⌥4`, gravar `⌃⌥5`, nota rápida `⌃⌥M`. Todos configuráveis e removíveis.

## Tamanhos

Toda tela tem **720 pt** de largura, então trocar de aba não mexe nas laterais nem no cabeçalho. Só a altura muda.

| Tela | Altura inicial |
|---|---|
| início | 236 |
| primeiro uso | 330 |
| demais | 480 |

Uma tela pede outra altura com `NotchModel.fitPanel(height:)`, de 160 a 600 pt, e o painel cresce ou encolhe com mola. Ao trocar de aba ou fechar, volta à altura inicial.

A faixa do topo, na altura do notch, só recebe conteúdo dos lados: o nome da tela ou a volta à esquerda, ações à direita. A navegação é uma pílula flutuante abaixo do painel: só ícones, e o da tela aberta mostra também o nome.
