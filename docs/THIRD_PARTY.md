# Dependências de terceiros

| Pacote | Licença | Uso |
|---|---|---|
| [GRDB.swift](https://github.com/groue/GRDB.swift) | MIT | Banco local |
| [MCP Swift SDK](https://github.com/modelcontextprotocol/swift-sdk) | Apache-2.0 e MIT | Conexões MCP |
| [swift-markdown](https://github.com/swiftlang/swift-markdown) | Apache-2.0 | Leitura de Markdown |
| [swift-cmark](https://github.com/swiftlang/swift-cmark) | BSD-2-Clause e MIT | Vem com o swift-markdown |
| [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) | MIT | Atalhos globais |
| [FluidAudio](https://github.com/FluidInference/FluidAudio) | Apache-2.0 | Transcrição multilíngue e falantes; inclui fastcluster (BSD-2-Clause) e VBx (Apache-2.0) |

O [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3-Clause) lê o que toca em qualquer app. Não é um pacote: o código da versão 0.9.1 fica em `Vendor/mediaremote-adapter`, sem mudanças, e vai dentro do app como um framework e um script.

O pacote MCP traz junto swift-nio, swift-crypto, swift-log e outros pacotes da Apple (Apache-2.0) e Yams (MIT), que contém o [LibYAML](https://github.com/yaml/libyaml) (MIT).

O FluidAudio entra só com o trait `Diarizer`. O trait `TTS`, ligado por padrão, traz um dicionário sob GPL-3.0: não ligue.

Os textos completos das licenças e os arquivos NOTICE vão dentro do app, em `App/Resources/THIRD_PARTY_NOTICES.txt`. Rode `scripts/notices.sh` depois de mudar uma dependência. O que o pacote não traz sozinho fica em `scripts/licences`.

## Fontes, desenhos e dados

| Item | Licença | Uso |
|---|---|---|
| [Geist e Geist Mono](https://github.com/vercel/geist-font) | OFL-1.1, texto em `NocthlyDesign/Resources/Fonts/OFL.txt` | Fonte da interface |
| [Simple Icons](https://github.com/simple-icons/simple-icons) | CC0-1.0 | Traçado de parte dos logos |
| [gilbarbara/logos](https://github.com/gilbarbara/logos) | CC0-1.0 | Traçado de parte dos logos |
| [thesvg](https://github.com/glincker/thesvg) | MIT | Letras do logo do vidIQ |
| [Lobe Icons](https://github.com/lobehub/lobe-icons) | MIT | Traçado de parte dos logos de IA |
| [Listas de palavras do BIP-39](https://github.com/bitcoin/bips/blob/master/bip-0039.mediawiki) | MIT | Reconhecer frases de recuperação de carteiras, para não guardá-las nos copiados |
| [Lucide](https://github.com/lucide-icons/lucide) | ISC | Ícones do filme em `docs/video`. Não vão dentro do app |

Dois logos não têm desenho livre completo e foram refeitos a partir do que a própria empresa mostra: o do Superhuman, do site superhuman.com, e o círculo e o triângulo do vidIQ, do ícone de vidiq.com. No do PostHog, o ouriço é branco, para aparecer sobre o preto.

As licenças acima cobrem o desenho dos arquivos, não as marcas. Nomes e logos são de seus donos, aparecem só para identificar o serviço e não indicam parceria nem apoio.

## Modelos baixados pela pessoa

Não vão dentro do app. Só são baixados se ela escolher o motor multilíngue em Ajustes > Reuniões.

| Modelo | Licença | Uso |
|---|---|---|
| NVIDIA Nemotron 3.5 ASR e Nemotron 3 Diarization, convertidos pela FluidInference | OpenMDW-1.1 | Transcrição multilíngue e separação de falantes |
