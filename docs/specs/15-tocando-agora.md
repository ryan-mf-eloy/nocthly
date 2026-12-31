# 15 · Tocando agora

A música ou o vídeo que está tocando em qualquer app do Mac, com a capa, no notch.

## Fechado

`LiveActivity.playing`: a capa pequena à esquerda do notch e as barras à direita, na cor da capa. É a atividade de menor prioridade: reunião, gravação e assistente ficam na frente. Pausado, some depois de 8 s. As duas pontas podem abrir o player com um clique (`onOpen`). As barras são uma animação do Core Animation, sem trabalho do app por quadro, e param quando a música para.

Na troca de faixa, o notch alarga por 3 s com a capa e o título. Vídeo não avisa, porque já está na frente da pessoa, nem o que ela pediu no próprio player. Os dois podem ser desligados.

## Player

Rota `.player`, filha de Início, e atalho `⌃⌥K`. Também abre pelo Início, onde o que toca aparece como uma linha com a capa e o botão de pausa.

- A capa grande, o título, quem canta ou publica e o ícone do app com o nome dele. O fundo do painel ganha a cor da capa, difusa, dentro da própria tela.
- Capa quadrada de música e quadro largo de vídeo têm desenhos próprios. O quadro que o app manda é a prévia do vídeo.
- Linha do tempo que se arrasta, com o tempo do ponto sob o ponteiro. Anterior, tocar ou pausar, próxima; em vídeo e podcast, 15 s para trás e para a frente. Aleatório e repetir só quando o app diz que aceita. Um botão que o app não aceita não aparece.
- Clicar na capa vai para o app que está tocando.
- Alguns apps dizem "nada" por um instante entre duas faixas: o fim só vale depois de 0,4 s.
- A posição é calculada no desenho, a partir do último valor e do ritmo. Só há relógio com a tela aberta e tocando.
- Nada tocando: a última música da sessão com "Tocar de novo", ou os players instalados para abrir.

## De onde vem

Duas fontes são ouvidas, e `MediaRoutes` diz em qual acreditar.

**Os próprios players**, pelo que a Apple e eles documentam:

| App | O que o dicionário dá |
|---|---|
| Música | título, artista, álbum, capa, tempo, posição, aleatório, repetir |
| Spotify | o mesmo; a capa vem como endereço, e repetir uma faixa só não existe |
| TV | título, série, capa, tempo, posição, anterior e próxima |
| QuickTime Player | nome do arquivo, tempo, posição |
| VLC | nome, tempo, posição, anterior e próxima |

- Perguntar ao player precisa da permissão de Automação, que só é pedida quando a pessoa aperta um botão. Até lá aparece o que o player anuncia ou, para quem não anuncia, o nome do app e os botões.
- A hora de perguntar vem de um aviso: o Core Audio diz quando o processo de um player começa e para de fazer som (`kAudioProcessPropertyIsRunningOutput`), sem permissão e sem ouvir nada. Música e Spotify também anunciam cada mudança por `DistributedNotificationCenter`; o mecanismo é público, os nomes não são documentados, e por isso nada depende só deles.
- Quem não anuncia é perguntado de novo no fim do que toca, e é a única espera; pausado ou parado, não há nenhuma. Uma posição escolhida no próprio app só é notada na próxima mudança ou ao abrir o player.
- `ScriptedPlayers` guarda o que se sabe; `PlayerScript` escreve os scripts, que rodam no `/usr/bin/osascript`. No Mac, um teste compila cada script contra o dicionário do app instalado.

**Todos os apps**, pelo [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3). É um caminho privado: o macOS não tem API pública para ler o que outro app toca, e desde o 15.4 só programas da Apple leem, então ele roda pelo `/usr/bin/perl` do sistema. Pode parar em qualquer versão nova. Um processo, que só acorda quando algo muda.

A regra:

- Enquanto o adaptador acompanha, ele fala, e os players não são perguntados: ele também nota a posição mudada no app.
- Se um player diz que toca e o adaptador fica 1 s calado, ou continua no que já acabou, vale o player, até o adaptador dizer algo novo.
- Um comando que o adaptador recusa vai direto ao player pelo nome. Um que ficou sem resposta não é repetido.
- Se o adaptador nunca falou de nada e um player toca, ou se ele terminou, os Ajustes dizem que só os players aparecem.
- "Só caminhos oficiais" (`usesOnlyOfficialWays`) não inicia o adaptador.

Nada disso sai do Mac, e o assistente não vê o que toca. A exceção é a capa do Spotify perguntada ao próprio Spotify, buscada no servidor dele.

### O que foi verificado e não serve (dezembro de 2026)

- [`MPNowPlayingInfoCenter`](https://developer.apple.com/documentation/mediaplayer/mpnowplayinginfocenter) e o framework [Now Playing](https://developer.apple.com/documentation/nowplaying) do macOS 27 publicam o que o próprio app toca. Não leem o dos outros.
- [`SystemMusicPlayer`](https://developer.apple.com/documentation/musickit/systemmusicplayer), que controla o app Música, não existe no macOS. O `ApplicationMusicPlayer` "doesn't affect the Music app's state".
- [Spotify Web API](https://developer.spotify.com/documentation/web-api/concepts/access-tiers): um app pessoal vale para "the app owner and up to five other Spotify users"; mais que isso exige empresa verificada.
- Navegadores: o dicionário do [Chromium](https://chromium.googlesource.com/chromium/src/+/main/chrome/browser/ui/cocoa/applescript/scripting.sdef) diz se uma aba faz som (`playing audio`), mas não o que toca, onde está nem como pausar. Só apareceriam executando JavaScript nas páginas da pessoa, e isso não fazemos. Navegadores aparecem só pelo adaptador.

## Fora desta versão

O vídeo ao vivo dentro do painel, letras e volume por app.
