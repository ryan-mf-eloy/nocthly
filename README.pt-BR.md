<p align="center"><img src="docs/assets/icon.svg" width="128" alt="Nocthly"></p>
<h1 align="center">Nocthly</h1>
<p align="center">Um copiloto de IA que vive no notch do seu Mac.<br><a href="README.md">Read in English</a></p>

Fechado, ele parece o notch. Aperte um atalho e ele se abre em um assistente que conhece suas notas, suas reuniões e as ferramentas que você conecta. Depois some de novo.

Nativo em Swift, código aberto, sem servidor, sem conta e sem telemetria.

> **Estado: inicial.** Tudo abaixo é compilado e testado pelo CI em Macs virtuais. O que precisa de um Mac real (o notch de verdade, chamadas, 120 Hz, suas contas) está em [docs/TESTE-NO-MAC.md](docs/TESTE-NO-MAC.md) e no [roadmap](docs/ROADMAP.md).

## O que ele faz

- **Assistente.** Claude, GPT e Gemini com a sua chave de API, ou pelos apps de linha de comando `claude`, `codex` e `agy` que você já usa, ou o modelo da Apple no próprio Mac. Ele lê à vontade e pergunta antes de enviar, mudar ou apagar qualquer coisa.
- **Reuniões.** Percebe a chamada, pergunta se deve ajudar e transcreve no seu Mac, com você e os outros separados. Quando dizem o seu nome, ele procura nas suas notas e ferramentas e sugere uma resposta que só você vê. No fim, decisões, tarefas e resumo.
- **Notas.** Editor Markdown com formatação ao vivo, comandos com `/`, links entre notas e IA na seleção. Pode espelhar em uma pasta, como um cofre do Obsidian.
- **Capturas.** Screenshots com setas, texto, desfoque e reconhecimento de texto. Gravação de tela com microfone e áudio do sistema.
- **Conexões.** Notion, Granola, Linear e Higgsfield com um clique; Slack, Google, GitHub e Obsidian com as suas credenciais; qualquer outro servidor MCP. Os resultados aparecem como widgets, não como texto.
- **Oculto em compartilhamentos de tela.** Veja abaixo o que isso quer dizer.

## Ocultação, sem exagero

Toda janela pede ao macOS para ficar fora das capturas, e o app testa no seu Mac se isso funciona. A Apple chama essa opção de legada, alguns métodos antigos de captura a ignoram e uma atualização pode mudar tudo. Os pontos laranja e roxo de microfone e captura de tela sempre aparecem. Não conte com isso para algo que não pode ser visto de jeito nenhum.

Avise as pessoas quando for transcrever. Em muitos lugares é lei. O Nocthly pede essa confirmação antes de cada reunião.

## Instalar

Precisa do macOS 26 ou mais recente, em Apple silicon.

Ainda não há versão publicada. Baixe o app da última [execução do CI](../../actions/workflows/ci.yml) (artefato `app`) ou compile. Ele não é notarizado: na primeira vez, vá em Ajustes do Sistema > Privacidade e Segurança e escolha **Abrir Mesmo Assim**.

O atalho é `⌃⌥N`, e você pode trocar.

## Compilar

```bash
open Nocthly.xcodeproj
```

Os módulos ficam em `Packages/NocthlyKit`. Os que não usam as interfaces da Apple também compilam e testam no Linux:

```bash
swift test --package-path Packages/NocthlyKit
```

Especificações em [docs/specs](docs/specs), dependências em [docs/THIRD_PARTY.md](docs/THIRD_PARTY.md).

## Privacidade

Tudo fica guardado no seu Mac. Texto e imagens vão só para o provedor de IA que você escolher e para as ferramentas que o assistente usar por você. O áudio nunca sai do Mac e é descartado por padrão. As chaves ficam no Keychain. Detalhes em [docs/specs/11-privacidade-e-seguranca.md](docs/specs/11-privacidade-e-seguranca.md).

Os apps de linha de comando rodam como você os instalou, com o seu login. O Nocthly nunca lê nem guarda os tokens deles. Para o Claude, a Anthropic recomenda a chave de API em apps de terceiros.

## Licença

[MIT](LICENSE). Os nomes de produtos são de seus donos; o Nocthly não tem relação com nenhum deles.
