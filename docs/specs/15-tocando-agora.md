# 15 · Tocando agora

A música ou o vídeo que está tocando em qualquer app do Mac, com a capa, no notch.

## Fechado

`LiveActivity.playing`: a capa pequena à esquerda do notch e as barras à direita, na cor da capa. É a atividade de menor prioridade: reunião, gravação e assistente ficam na frente. Pausado, some depois de 8 s. As barras são uma animação do Core Animation, sem trabalho do app por quadro, e param quando a música para.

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

O macOS não tem API pública para isso, e desde o 15.4 bloqueia o caminho privado para apps comuns. `NocthlyMedia` usa o [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3), que lê pelo `/usr/bin/perl` do sistema, e só quando a função está ligada. Um processo, que só acorda quando algo muda.

Se ele falhar em uma versão nova do macOS, o app passa para Música e Spotify por AppleScript, com a permissão de Automação pedida na hora do primeiro comando, e os Ajustes dizem o que está em uso. Nada disso sai do Mac, e o assistente não vê o que toca. A exceção é a capa do Spotify nesse modo alternativo, buscada no servidor do próprio Spotify.

## Fora desta versão

O vídeo ao vivo dentro do painel, letras e volume por app.
