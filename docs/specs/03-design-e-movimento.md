# 03 · Design e movimento

## Linguagem

Preto do hardware como base, conteúdo em branco com hierarquia por opacidade, uma cor de destaque por serviço. Cantos contínuos. Nada de bordas pesadas ou sombras dentro do painel.

| Token | Valor |
|---|---|
| texto primário / secundário / terciário | branco 100% / 62% / 38% |
| superfície / superfície ativa / linha | branco 7% / 13% / 9% |
| destaque | `#8B7CFF` |
| sucesso / atenção / perigo | `#34D399` / `#FBBF24` / `#FF6B6B` |
| raio: painel / cartão / controle | 30 / 16 / 10 |
| espaço | múltiplos de 4 |
| fonte | SF Pro; título 15 semibold, corpo 13, legenda 11; números tabulares |

Contraste mínimo de 4,5:1 para texto que se lê; o terciário só serve para apoio. Alvos de clique de 28 pt ou mais. Tudo tem rótulo de acessibilidade e funciona por teclado.

## Fundos

- **Sólido:** `#000`.
- **Gradiente:** preto opaco até abaixo do notch e transição para preto translúcido sobre `NSVisualEffectView` (`.behindWindow`), recortado pela mesma forma. A translucidez ajusta a opacidade final de 86% a 40%. O desfoque só existe enquanto o painel está aberto. Com "Reduzir transparência" ligado, usa o sólido.

## Rosto e ícone

O rosto é vetorial, medido da imagem de referência: dois olhos arredondados, nariz em "J" e sorriso. O ícone é o rosto branco centralizado sobre preto. Dentro do app ele tem estados: neutro, piscando, ouvindo (olhos atentos), pensando (olhos alternados), falando e erro. Só anima quando visível.

## Movimento

| Transição | Mola (resposta, amortecimento) |
|---|---|
| abrir | 0,42 · 0,78 |
| fechar | 0,34 · 0,92 |
| trocar de rota | 0,38 · 0,86 |
| compacto e aviso | 0,40 · 0,74 |

- Toda animação é interrompível: abrir durante o fechamento parte de onde está.
- O conteúdo entra depois da forma (atraso de 60 ms) com opacidade, desfoque de 8 → 0 e escala 0,97 → 1. Sai antes dela.
- Listas entram em sequência de 18 ms por item, até 8 itens.
- "Reduzir movimento" (do sistema ou do app) troca molas por esmaecimento de 150 ms. O app lê isso de uma chave própria, `\.nocthlyReduceMotion`.
- Nenhum `TimelineView`, timer ou animação contínua na fase `disguised`.

## Componentes (`NocthlyDesign`)

`NotchShape`, `NotchBackground`, `FaceView`, `NTheme`, `NButton`, `NIconButton`, `NPill`, `NSegmented`, `NTextField`, `NSearchField`, `NToggle`, `NSlider`, `NMenu` (desenhado no painel), `NRow`, `NCard`, `NEmptyState`, `NBanner`, `NProgress`, `Waveform`, `MarkdownView`, `WidgetView`, `ServiceIcon`, `SnapshotScene`.
