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

`macos-26` (Xcode padrão) e `xcode-27`, além de Linux. Cada envio publica `.app`, imagens, vídeo e logs. Com um pull request aberto de uma branch `claude/**`, só o envio roda: o resultado dele aparece no pull request. Avisos do compilador em código próprio são tratados como defeito.

## Orçamento de desempenho

| Medida | Limite |
|---|---|
| CPU parado, média de 30 s | 0,5% |
| Atalho até o primeiro quadro | 100 ms |
| Memória parado | 150 MB |
| Animação | sem quadro acima de 16 ms no CI; 8 ms no Mac com 120 Hz |

`NOCTHLY_PERF=1` faz o app medir a si mesmo e escrever o resultado. O CI roda em um Mac virtual e só falha longe do orçamento: mediana da abertura acima de 150 ms, CPU parado acima de 1% ou memória acima de 150 MB.

`NOCTHLY_PERF=rest` mede só o notch fechado. O CI usa para o app de verdade com os copiados ligados, com música tocando e com os dois, e mostra os números como avisos da execução. Ainda não falha por eles: primeiro é preciso conhecer os valores. A mesma medida com `--fake-notch`, que tem a área sobre a câmera (spec 02), falha nos limites acima. O relatório diz em `pullWatch` como o gesto era percebido durante a medida: `scrolling` ou `area`.

O CI também puxa o notch com eventos de trackpad sintéticos, com e sem câmera, e conta quantas vezes o app acorda com o ponteiro andando sobre ele. Por enquanto só avisa.

## Release

`release.yml` roda em tags `v*` e faz um rascunho com DMG, zip e somas, que a pessoa revisa e publica. Também roda à mão e em pull requests que mexem no pacote: aí não há segredos nem publicação, e serve para provar que o DMG sai e abre.

| Script | O que faz |
|---|---|
| `release.sh [versão]` | Compila para Apple silicon com as versões travadas, assina, faz o DMG e o zip |
| `sign-app.sh` | Assina de dentro para fora: framework, `nocthly-bridge`, app. O CI usa o mesmo |
| `notarize.sh` | Envia o DMG, espera, guarda o relatório e falha se a Apple não aceitar |
| `check-release.sh` | Abre o DMG, copia o app, confere assinatura e textos de permissão nos dois idiomas, e abre o app com dados de exemplo |
| `test-release.sh` | Testa os scripts acima com programas da Apple de mentira, inclusive o caminho com segredos. Roda no Linux |

| Com | Assinatura | Quem baixa |
|---|---|---|
| Nada | Ad hoc | Abre com "Abrir Mesmo Assim" e dá as permissões de novo a cada versão |
| `SIGNING_CERT_P12` próprio (`make-signing-cert.sh`) | A mesma em toda versão | Igual, mas as permissões ficam |
| Developer ID e `NOTARY_*` | Da Apple, com carimbo de hora, notarizada e grampeada | Só abre |

O runtime protegido está ligado nos três. O caminho com Developer ID foi conferido com a documentação e com os programas de mentira, mas **nunca rodou com uma conta de verdade**. A primeira tag deve ser olhada com calma.

As versões das dependências ficam em dois `Package.resolved`: o do pacote e o do projeto do Xcode. O CI e o release usam `-disableAutomaticPackageResolution`. Ao mudar uma dependência, atualize os dois em um Mac. No Linux, `swift package resolve` tira do primeiro os pacotes que só o macOS usa: não envie essa mudança.

Sem notarização, quem baixa abre uma vez em Ajustes do Sistema > Privacidade e Segurança > Abrir Mesmo Assim.
