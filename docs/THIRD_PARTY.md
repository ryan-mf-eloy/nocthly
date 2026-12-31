# Dependências de terceiros

| Pacote | Licença | Uso |
|---|---|---|
| [GRDB.swift](https://github.com/groue/GRDB.swift) | MIT | Banco local |
| [MCP Swift SDK](https://github.com/modelcontextprotocol/swift-sdk) | Apache-2.0 e MIT | Conexões MCP |
| [swift-markdown](https://github.com/swiftlang/swift-markdown) | Apache-2.0 | Leitura de Markdown |
| [swift-cmark](https://github.com/swiftlang/swift-cmark) | BSD-2-Clause e MIT | Vem com o swift-markdown |
| [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) | MIT | Atalhos globais |
| [FluidAudio](https://github.com/FluidInference/FluidAudio) | Apache-2.0 | Transcrição multilíngue e falantes; inclui fastcluster (BSD-2-Clause) e VBx (Apache-2.0) |

O pacote MCP traz junto swift-nio, swift-crypto, swift-log e outros pacotes da Apple (Apache-2.0) e Yams (MIT).

O FluidAudio entra só com o trait `Diarizer`. O trait `TTS`, ligado por padrão, traz um dicionário sob GPL-3.0: não ligue.

Os textos completos das licenças e os arquivos NOTICE vão dentro do app, em `App/Resources/THIRD_PARTY_NOTICES.txt`. Rode `scripts/notices.sh` depois de mudar uma dependência.

## Modelos baixados pela pessoa

Não vão dentro do app. Só são baixados se ela escolher o motor multilíngue em Ajustes > Reuniões.

| Modelo | Licença | Uso |
|---|---|---|
| NVIDIA Nemotron 3.5 ASR e Nemotron 3 Diarization, convertidos pela FluidInference | OpenMDW-1.1 | Transcrição multilíngue e separação de falantes |
