# 04 · Ocultação

## O que se sabe

- `NSWindow.sharingType = .none` tira a janela da captura moderna em medições de terceiros no macOS 26.6.2 e 27.2.1.
- A Apple descreve `.none` como "a legacy constant that macOS no longer uses" e diz "Don’t use this value to hide or omit content from being captured" ([documentação](https://developer.apple.com/documentation/appkit/nswindow/sharingtype-swift.enum/none)). Há relato de falha no 26.3.1.
- **Não existe caminho oficial para esconder uma janela.** O que a Apple indica no lugar é o FairPlay Streaming, que protege vídeo e não interface. O filtro do ScreenCaptureKit (`SCContentFilter`) só vale para quem captura, então serve às nossas capturas e não às dos outros. A Sobreposição do Apresentador só acrescenta a câmera à imagem compartilhada. Nada disso mudou no macOS 26 nem no 27, até onde a documentação diz.
- `AVCaptureScreenInput` e `CGDisplayStream` (APIs antigas) ainda enxergam a janela.
- Indicadores do sistema (pontos laranja e roxo) não podem ser escondidos.
- Quem digita no painel pode abrir janelas do sistema que o app não controla e que aparecem nas capturas: a lista de candidatos dos métodos de entrada (japonês, chinês e outros), o aviso de troca do idioma do teclado, o painel de emoji e o ditado. Também o menu de contexto pedido por uma tecnologia assistiva. A lista de acentos ao segurar uma tecla fica desligada no app, a não ser que a pessoa a tenha ligado no sistema inteiro (`ApplePressAndHoldEnabled`).

Logo, **o app nunca promete ocultação total**. Ele aplica o que existe, mede e mostra o resultado.

## Regras

1. Toda janela nasce em `StealthWindowFactory`, inclusive o cartão que guia nos Ajustes do Sistema e a área transparente sobre a câmera (spec 02), com `sharingType` definido antes de aparecer. Um teste percorre o código e falha se outro arquivo criar `NSWindow` ou `NSPanel`.
2. O valor nunca muda em uma janela viva. Trocar o ajuste recria as janelas.
3. Menus, dicas, alertas e confirmações são desenhados dentro do painel. Não usar `NSMenu`, `.popover`, `.alert`, `.sheet`, `.help` ou `Menu`.
4. Sem `UNUserNotification`: avisos são `Peek`.
5. Seletores do sistema, de arquivo ou de janela (spec 09), aparecem em compartilhamentos. Antes de abrir um, o app avisa se houver reunião em curso.
6. Capturas feitas pelo próprio Nocthly excluem suas janelas pelo filtro do ScreenCaptureKit.

## Autoteste

`StealthProbe` cria duas janelas pequenas: uma sentinela com `.none` e um controle visível, com cores únicas. Captura a tela com `SCScreenshotManager` e com `SCStream`, e conta os pixels de cada cor.

| Resultado | Condição | Texto |
|---|---|---|
| Oculto | Controle visível e sentinela ausente nos dois métodos | "Oculto nas capturas modernas" |
| Não garantido | Sentinela visível em algum método | "Este macOS mostra o Nocthly" |
| Inconclusivo | Sem permissão ou controle ausente | "Não foi possível verificar" |

Roda ao ligar a ocultação, assim que a Gravação de Tela é permitida e quando a versão do macOS muda. Nunca pede a permissão: lê a de agora com `ScreenAccess`, porque a resposta oficial fica velha até reabrir o app. O resultado fica em Ajustes > Privacidade com a ressalva sobre APIs antigas.

O CI confere o app inteiro, com `scripts/ci-capture.sh`: a tela capturada com o notch fechado, e depois com o painel aberto, tem de ser igual à de antes de abrir o app, ponto por ponto. A área sobre a câmera é transparente e não apareceria de qualquer jeito, então ele também pergunta ao macOS por cada janela do app na tela (`kCGWindowSharingState`), e falha se alguma puder ser capturada ou se a área não estiver lá.

## Proteções extras

- Atalho de pânico.
- Recolhimento automático quando uma chamada começa.
