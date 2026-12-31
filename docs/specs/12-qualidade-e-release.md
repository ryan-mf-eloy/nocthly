# 12 · Qualidade e release

## Testes

| Camada | Como | Onde |
|---|---|---|
| Lógica | Swift Testing, sem rede | Linux e macOS |
| Provedores | Respostas gravadas e transporte falso | Linux e macOS |
| CLIs | Executável falso que repete transcrições gravadas | Linux e macOS |
| MCP | Servidor em memória do próprio SDK | Linux e macOS |
| Telas | `nocthly-snapshots` gera PNG de cada cena, nos dois idiomas | macOS |
| App | Abre em modo demonstração e captura a tela real | macOS |
| Mac real | Roteiro em `docs/TESTE-NO-MAC.md` | Pessoa |

## CI

`macos-26` (Xcode padrão) e `xcode-27`, além de Linux. Cada envio publica `.app`, imagens, vídeo e logs. Avisos do compilador em código próprio são tratados como defeito.

## Orçamento de desempenho

| Medida | Limite |
|---|---|
| CPU parado, média de 30 s | 0,5% |
| Atalho até o primeiro quadro | 100 ms |
| Memória parado | 150 MB |
| Animação | sem quadro acima de 16 ms no CI; 8 ms no Mac com 120 Hz |

`NOCTHLY_PERF=1` faz o app medir a si mesmo e escrever o resultado. O CI roda em um Mac virtual e só falha longe do orçamento: mediana da abertura acima de 150 ms, CPU parado acima de 1% ou memória acima de 150 MB.

## Release

`release.yml` roda em tags `v*`. Com os segredos da conta Apple: Developer ID, runtime protegido, notarização e grampo. Sem eles: assinatura com certificado próprio, se houver, ou ad hoc. Gera DMG e zip. A publicação é um rascunho que a pessoa revisa.

Sem notarização, quem baixa abre uma vez em Ajustes do Sistema > Privacidade e Segurança > Abrir Mesmo Assim.
