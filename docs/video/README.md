# O filme

Um comercial de 1 min 19 s, em português e em inglês, feito só com código: uma página que sabe se desenhar em qualquer instante, um roteiro de movimento e uma trilha sintetizada. Nada foi gravado, comprado ou gerado por IA de imagem.

Assista: [inglês](../assets/video/nocthly-en.mp4), [português](../assets/video/nocthly-pt.mp4). O README do projeto usa sempre a versão em inglês.

| Arquivo | Papel |
|---|---|
| `strings.mjs` | Todos os textos, nos dois idiomas |
| `build.mjs`, `film.css` | Montam `film-<idioma>.html`, com cada objeto parado |
| `film.js` | O movimento. `frame(t)` desenha o segundo `t`, sempre igual |
| `effects.js`, `wallpaper.js` | As faixas do esforço máximo e o papel de parede |
| `music.py` | A trilha e os sons, em Python com numpy |
| `render.mjs` | Fotografa quadro a quadro e junta com o som |
| `still.mjs` | Uma folha com alguns instantes, para conferir |

Tudo cai na batida: 100 por minuto, um compasso a cada 2,4 s. Mudar a hora de uma cena em `film.js` pede mudar também em `music.py`.

## Refazer

Precisa de Node com Playwright, ffmpeg e Python com numpy.

```bash
node docs/video/build.mjs pt
```

```bash
node docs/video/render.mjs pt out
```

O resultado fica em `out/nocthly-pt.mp4`. Cada cena vira um arquivo próprio: para refazer uma só, apague o dela em `out/pt-60/`.

## Honestidade

O filme é ilustrativo. As telas são redesenhadas, os dados e as pessoas são fictícios e os tempos foram encurtados. A cena da ocultação mostra o comportamento padrão, que depende do macOS; por isso ela diz que o app testa isso no Mac da pessoa.
