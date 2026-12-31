# 03 · Design e movimento

As maquetes que servem de alvo estão em [`docs/design/`](../design/).

## Princípios

1. **Uma superfície só.** O conteúdo fica direto no preto do painel. Agrupe com espaço e, se precisar, com um fio de meio ponto. Nunca uma caixa dentro de outra. Só têm fundo os controles (botão, campo de busca, alça) e os objetos (mensagem, evento, imagem, aviso que flutua).
2. **Uma coisa por vez.** Cada tela tem um foco e no máximo um botão branco. O que é raro fica no menu "…" ou aparece ao passar o ponteiro.
3. **Mostrar em vez de explicar.** Estado vira ponto, ícone, miniatura ou número. Uma frase de apoio só existe quando muda a decisão da pessoa. Se tirar o texto não faz falta, tire.
4. **Automático primeiro.** Detecte, preencha e siga. Peça só o que não dá para descobrir, num campo só, que aceita o que a pessoa tem na mão.
5. **Ida e volta sempre iguais.** O cabeçalho diz onde você está ou para onde volta. Entrar desliza da direita, voltar desliza da esquerda.
6. **Quase sem cor.** A interface é branca sobre preto. A cor vem do conteúdo: logos, eventos, pessoas, imagens. O roxo do Nocthly é só para o próprio Nocthly e para o que está ao vivo.

## Cores, medidas e texto

| Token | Valor |
|---|---|
| texto primário / secundário / terciário | branco 100% / 60% / 38% |
| superfície / ativa / pressionada | branco 8% / 14% / 18% |
| fio (0,5 pt) | branco 13% |
| flutuante | branco 8,5% opaco, com fio |
| Nocthly e ao vivo | `#8B7CFF`, texto `#B4AAFF` |
| sucesso / atenção / perigo | `#34D399` / `#FBBF24` / `#FF7373` |
| raio: painel / flutuante / objeto / controle / pequeno | 26 / 14 / 12 / 10 / 6 |
| margem lateral do conteúdo | 24 |
| altura de linha de lista | 36 |
| altura de botão: pequeno / normal / grande | 26 / 28 / 34 |
| altura de campo: normal / grande / `display` | 32 / 38 / 40 |
| alvo de clique mínimo | 28 |

Fonte: **Geist**, com **Geist Mono** para código. Vai dentro do app (OFL-1.1). Dígitos tabulares onde o número muda.

| Estilo | Tamanho | Uso |
|---|---|---|
| `hero` | 36 | um número ou hora que é o assunto da tela |
| `display` | 22 | a linha de escrever do Início, os títulos do primeiro uso |
| `heading` | 17 | o nome da coisa numa tela de detalhe |
| `title` | 13,5 médio | o nome da tela, no cabeçalho |
| `reading` | 13,5 | texto para ler: respostas, resumos |
| `label` / `body` | 12,5 médio / 12,5 | nomes e linhas |
| `caption` / `captionStrong` | 11 | horas, lugares, apoio |
| `code` | 11,5 mono | código |

Use `.nText(_:)`, que também acerta o espaço entre letras. O negrito é raro: a hierarquia vem do tamanho e da opacidade.

Contraste mínimo de 4,5:1 para o que se lê. O terciário é só para apoio. Tudo tem rótulo de acessibilidade e funciona por teclado.

## Estrutura de uma tela

- `NScreen` monta o cabeçalho na faixa do notch: à esquerda o nome da tela ou "‹ Lugar"; à direita, de 0 a 3 ações em ícone; no meio nada, porque ali é o hardware.
- Numa tela de detalhe o nome da coisa vem no conteúdo, em `heading`, com uma linha de apoio em `caption`.
- `NPages` troca as telas de um mesmo lugar, com direção. Esc, ⌘[ e dois dedos para a direita voltam (spec 02).
- Nada depende do teclado: tudo o que uma tecla faz tem um lugar para clicar, porque o painel quase sempre está sem ele.
- A pílula abaixo do painel mostra só ícones. O da tela aberta se abre em ícone e nome.
- Listas usam `NRow`, com ícone, nome e, na mesma linha ou abaixo, no máximo um apoio. O destaque do ponteiro passa 12 pt do texto dos dois lados, então o texto fica alinhado com o resto da tela.

## Acessibilidade

- **Aumentar contraste:** os textos secundário e terciário, os fundos de controle e os fios ficam mais fortes (`NTheme.IncreasedContrast`), com 7:1 nos textos sobre o preto.
- **Diferenciar sem cor:** o ponto de estado vira triângulo no aviso e quadrado no erro; o do projeto vira o símbolo dele.
- **VoiceOver:** o foco fica na lista ou na pergunta inteira, então o app anuncia o item que a seta destaca, a pergunta e o botão que o Return aciona, e o erro de um campo quando aparece. As ações de uma linha, que só surgem com o ponteiro, ficam sempre à mostra. Um aviso com botão dura 30 s.
- **Reduzir movimento e transparência:** ver "Movimento" e "Fundos".

## Atalhos globais

O gravador recusa, e diz por quê, o que já é do Nocthly, o que o macOS lista nos Ajustes do Sistema, o que ele guarda sem listar (⌘Tab, ⌥⌘Esc, ⇧⌘Q, ⌃⌘Q, ⌃⌘Espaço) e os padrões de quase todo app (⌘C, ⌘H, ⇧⌘Z). O macOS não diz se outro app já usa uma combinação, e deixa dois apps com a mesma: nesse caso os dois respondem.

## Imagens dentro de um resultado

Uma imagem `data:` aparece como as outras, mas não abre no navegador. Só base64 de PNG, JPEG, GIF, WebP ou HEIC, conferido nos bytes e não no nome, até 10 MB e 64 milhões de pontos. SVG nunca.

## Marcas

Os logos de serviços e provedores são vetores, sem placa e na cor deles. Marcas que são pretas no original aparecem em branco. Um serviço fora do catálogo é reconhecido pelas palavras do nome ou do endereço; se não for, ganha a inicial numa cor estável. As marcas são de seus donos e só identificam o serviço (ver `docs/THIRD_PARTY.md`).

Onde o conteúdo vem de um serviço, o logo dele aparece ao lado do nome.

## Agenda

O tempo é uma linha, e os eventos são pequenos notches pendurados nela: cantos de cima côncavos, cantos de baixo redondos, na cor do evento. O que está mais perto desce mais. O rosto anda pela linha e marca o agora; a parte que já passou da linha é clara. Um horário livre ou uma proposta é um notch tracejado. Vários dias são linhas finas, uma por dia, com notches pequenos. Nunca um retângulo com borda à esquerda.

## Esforço máximo

`NEffortSlider` mostra exatamente os níveis que o modelo aceita. No último, a linha se abre numa faixa com um desenho em movimento, um por fabricante e linha de modelos (`EffortEffect`): Claude em pixels com o rosto do Nocthly, OpenAI em pontos (ondas, sol, colinas, lua), Gemini em partículas de luz, um desenho pelo nome de cada modelo (`EffortLight`): Carbon é uma rede de grafeno, Neon são tubos de gás, Helium são bolhas que sobem, Hydrogen é um elétron em volta do núcleo, Flash são riscos rápidos, Flash-Lite é uma estrelinha de festa, e Pro ou um nome desconhecido é uma aurora. Cada desenho é uma função do tempo, sem estado guardado. O `NModelChip` guarda o mesmo desenho, pequeno e discreto, atrás do nome do modelo, a no máximo 16 quadros por segundo. Só anima à vista: o chip some com o painel, um nível abaixo do último não tem desenho, e com movimento reduzido ele fica parado.

## Fundos

- **Sólido:** `#000`.
- **Gradiente:** preto opaco até abaixo do notch e transição para preto translúcido sobre `NSVisualEffectView` (`.behindWindow`), recortado pela mesma forma. A translucidez ajusta a opacidade final de 86% a 40%. O desfoque só existe enquanto o painel está aberto. Com "Reduzir transparência" ligado, usa o sólido.

A página de um app (MCP) fica sempre sobre o preto do painel. O `WKWebView` não tem API pública para ser translúcido no Mac, e o `WebView` do SwiftUI, que tem, abre janelas que escapam da ocultação. No sólido não se vê diferença; no gradiente, as bordas do preto se desfazem. Página feita para fundo branco ganha branco.

## Rosto e ícone

O rosto é vetorial, medido da imagem de referência: dois olhos arredondados, nariz em "J" e sorriso. O ícone é o rosto branco centralizado sobre preto. Dentro do app ele tem estados: neutro, piscando, ouvindo (olhos atentos), pensando (olhos alternados), falando e erro. Só anima quando visível.

## Movimento

| Movimento | Mola (resposta · amortecimento) |
|---|---|
| abrir | 0,42 · 0,78 |
| fechar | 0,34 · 0,92 |
| trocar de aba | 0,38 · 0,86 |
| painel que cresce ou encolhe | 0,32 · 0,9 |
| compacto e aviso | 0,40 · 0,74 |
| ir e voltar entre páginas | 0,36 · 0,92 |
| controle muda de estado | 0,28 · 0,9 |
| apertar | 0,18 · 0,9 |

- Forma, conteúdo e navegação saem do mesmo contorno interpolado, então nunca se desencontram.
- Toda animação é interrompível: abrir durante o fechamento parte de onde está.
- O conteúdo entra depois da forma (60 ms) com opacidade e desfoque de 8 → 0, e sai antes dela. Ao trocar de aba, desliza 44 pt no sentido da pílula.
- A navegação cai de baixo do painel, por último.
- Ícones que mudam de sentido trocam com `symbolEffect(.replace)`. Números rolam com `numericText`. O que foi concluído desenha um visto (`NCheckmark`).
- Espera: até 300 ms nada; depois o botão vira um anel, o texto que vem recebe um brilho (`nShimmer`) ou o rosto pensa. Nunca um esqueleto cinza.
- Listas entram em sequência de 18 ms por item, até 8 itens, só na primeira vez que aparecem.
- "Reduzir movimento" (do sistema ou do app) troca molas por esmaecimento de 150 ms. O app lê isso de uma chave própria, `\.nocthlyReduceMotion`.
- Nenhum `TimelineView`, timer ou animação contínua na fase `disguised`.

## Componentes (`NocthlyDesign`)

| Grupo | Componentes |
|---|---|
| Estrutura | `NScreen`, `NPanelHeader`, `NBack`, `NPages`, `NScroll`, `NDivider`, `NSectionHeader`, `NRow`, `NPlainRow` (com controles ao lado), `NExpandableRow` (abre no lugar) |
| Escolher | `NPill`, `NSegmented`, `NMenu`, `NPopover`, `NPicker`, `NChoice` (miniaturas), `NStepSlider` (níveis), `NEffortSlider` (esforço), `NModelPicker` e `NModelChip` (modelo e esforço), `NProjectSwitcher` (o projeto em uso), `NToggle`, `NSlider` |
| Escrever | `NTextField` (`regular`, `large`, `display`), `NSecureField`, `NTextArea`, `NSearchField`, `NLineField` (uma linha sem moldura, base dos outros; o texto de exemplo é desenhado por ela, porque o do AppKit desce e é cortado quando o campo ganha o teclado) |
| Agir | `NButton`, `NIconButton`, `NConfirm`, `NToast` |
| Dizer | `NBanner`, `NEmptyState`, `NStatusDot`, `NStepDots`, `NCheckmark`, `NSpinner`, `nShimmer`, `NShortcutHint`, `NKeycaps` |
| Pedir permissão | `NPermissionPrompt` (no lugar do conteúdo que falta), `NPermissionButton` (numa linha), `NPermissionSteps` ("Você" e "Os outros") |
| Mostrar | `ServiceIcon`, `NAppIcon` (o ícone de um app deste Mac), `NMediaCover` e `NPlayingBars` (o que toca), `NProjectMark`, `NAvatar`, `NAvatarStack`, `NFileChip` e `NFileIcon` (um arquivo, pelo tipo), `NocthlyFace`, `Waveform`, `MarkdownView`, `NServiceHead`, `WidgetView`, `NEventLine`, `NDayLines`, `ActionPreview`, `NotchShape`, `NotchBackground` |
