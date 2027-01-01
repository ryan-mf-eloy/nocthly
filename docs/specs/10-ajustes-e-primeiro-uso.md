# 10 · Ajustes e primeiro uso

## Ajustes

Uma coluna de nomes à esquerda, sem ícones, e o conteúdo à direita, direto no painel. A busca do cabeçalho encontra qualquer ajuste pelo nome ou por outra palavra para a mesma coisa, em português e em inglês, com ou sem acento. Ela abre a seção, desdobra o que for preciso e acende a linha por um instante. As setas trocam de seção e Tab entra no conteúdo.

| Seção | Conteúdo |
|---|---|
| Geral | Atalho principal com teclas grandes, os outros numa linha que abre, abrir puxando o notch, idioma, idioma do ditado, abrir no login, tela, abrir pronto para digitar, fechar ao clicar fora |
| Aparência | Fundo por miniaturas, transparência com o painel mudando na hora, animações |
| Inteligência | Provedores juntos, com estado e uma ação; quem responde (modelo e esforço) no assistente e nas reuniões; o resto em linhas que abrem |
| Assistente | Preferências, skills, conhecimento, jargões e memória. Ver abaixo |
| Onde guardar | Este Mac, iCloud Drive, Google Drive, Dropbox, OneDrive, Box ou outra pasta; o que vai para lá |
| Reuniões | Quem transcreve, quantos minutos antes avisar de cada reunião da agenda, o que fazer quando te chamam, imagens automáticas, áudio, quanto avisar das chamadas e de quais apps não, depois de quanto tempo apagar |
| Capturas | Ver spec 09 |
| Notas | Tamanho da letra, pasta própria (um cofre do Obsidian, por exemplo) |
| Copiados | Ligar, pausar, por quanto tempo guardar, prévia dos links, deixar de fora o que parece segredo, apps que nunca entram (os de senhas já estão lá e não saem), apagar. Um prazo menor diz quantos itens vão embora e pergunta antes |
| Tocando agora | Ligar, capa e barras com o notch fechado, nome de cada faixa, só caminhos oficiais, de onde vem |
| Privacidade | Ocultação com o resultado do teste, o que fica e o que sai, permissões, o que roda sem perguntar, exportar tudo, apagar dados. No rodapé: versão, licenças, apresentação e atualização |

- Mudanças valem na hora, sem botão de salvar. Se o disco recusar, toda seção diz que elas só valem até fechar o app, nas palavras do app: o erro do sistema vem no idioma do Mac.
- Cada linha tem nome e controle. Uma segunda linha só quando a pessoa não teria como saber a consequência.
- Um provedor aparece uma vez só, com o caminho que funciona: a assinatura pelo CLI, quando ele está instalado e conectado, ou a chave. Ver spec 05. Quando falta entrar na conta, "Entrar" copia o comando, abre o Terminal e o app percebe sozinho quando deu certo.
- Colar uma chave em qualquer campo de IA reconhece de quem ela é pelo formato, guarda no Keychain, testa e a linha ganha um visto. A chave nunca volta a aparecer. Remover a chave também esquece o modelo e o esforço escolhidos naquele serviço.
- O que pouca gente muda fica atrás de "Mais" ou de uma linha que abre. As licenças têm uma página própria, lida de `THIRD_PARTY_NOTICES.txt`.
- "Procurar atualização" consulta a última versão publicada no GitHub (`GET /repos/…/releases/latest`, que ignora rascunhos e prévias) só quando a pessoa aperta o botão, e leva à página de download. Quem não aperta não fica sabendo de uma versão nova: o app não consulta nada por conta própria. O app não se atualiza sozinho: as janelas de um atualizador pronto (Sparkle) são do sistema e apareceriam em compartilhamentos.

## Assistente

O que faz o assistente conhecer a pessoa, em cinco partes que trocam no lugar. Só uma aparece por vez.

- **Preferências:** nome e apelidos, o que faz, tom, tamanho, idioma e instruções. Um exemplo parado mostra como soa a resposta com o tom e o tamanho escolhidos; foi escrito à mão, nada é perguntado a um modelo. Nome, apelidos e instruções vieram de Reuniões e de Inteligência, com o que já estava preenchido. Sem nome, a linha de Reuniões sobre chamados leva até aqui.
- **Skills:** uma linha para cada, com o que faz e a chave de ligar. Arrastar, escolher ou escrever uma: nome, quando usar e o que fazer. As que já existem no Mac para outros assistentes aparecem à parte, desligadas.
- **Conhecimento:** arrastar do Finder, escolher ou colar. Cada fonte mostra o tipo, como vai a leitura e quantos arquivos, e se relê ou se remove. Um texto escrito ali fica guardado mesmo se o painel fechar ou o app encerrar no meio.
- **Jargões:** "OKR: metas do trimestre" e Return. Um clique abre o termo: significado, como se ouve, projeto.
- **Memória:** as três escolhas (Pergunta antes, Sozinho, Desligada) e a lista do que foi guardado. Um clique edita, a lixeira esquece.

As listas mostram tudo, com o nome do projeto na linha do que é de um só. O projeto ao lado do campo decide onde vale o que entrar; sem projetos, ele não aparece. O que muda se salva sozinho e o que se remove tem "Desfazer". O que cada parte faz está na spec 05.

## Onde guardar

Uma pasta geral para o app inteiro, com uma subpasta por assunto: Reuniões, Capturas, Notas. De fábrica é `~/Pictures/Nocthly`.

- Os drives aparecem como logos. Os instalados neste Mac estão prontos: um clique escolhe, e o app deles envia para a nuvem. O que não está instalado aparece apagado e leva à página dele. Não há conta para conectar nem chave para guardar.
- O banco de dados do Nocthly e uma cópia das imagens das reuniões ficam sempre neste Mac. Se o drive estiver fora do ar, nada se perde: o que falta vai quando ele voltar.
- Trocar de pasta oferece uma vez, em uma linha, levar o que já existe, também de uma pasta escolhida no meio do caminho. Nada é apagado do lugar antigo sem a pessoa pedir.
- Capturas e Notas podem ter uma pasta só delas.

**Drives** (`CloudDrives`). Achados pelos nomes em `~/Library/CloudStorage`, pelo iCloud Drive e, sem eles, pelas pastas antigas (`~/Dropbox`). Cada conta é um lugar, com um nome curto. Olhar dentro de um drive faz o macOS perguntar à pessoa, então isso só acontece depois da escolha, com o motivo em `NSFileProviderDomainUsageDescription`. O Google só aceita arquivos em "Meu Drive", cujo nome segue o idioma do sistema: o app supõe o nome e o corrige depois da escolha. Disponível quer dizer que um arquivo minúsculo foi gravado e apagado ali, fora da thread principal e com limite de tempo: um drive travado não trava o app.

**Reuniões** (`MeetingExporter`). Uma pasta `2026-07-30 Título` por reunião terminada. As de antes do primeiro uso só vão quando a pessoa escolhe uma pasta ou desliga e liga a opção, que avisa disso. Em Ajustes > Reuniões, as reuniões podem sair do app depois de 30 dias, 90 dias ou 1 ano: se alguma já passou do prazo, o app diz quantas e pergunta antes. As notas e os arquivos da pasta ficam:

| Arquivo | Conteúdo |
|---|---|
| `00h12m05.png` | Cada imagem, com o minuto da reunião |
| `Notas.md` | Título, pessoas, resumo e as imagens |
| `Transcrição.md` | Quem disse o quê, com as imagens no lugar delas |

- Acompanha o título, o resumo e as imagens. É um caminho só: o que a pessoa muda ali não volta para o app.
- Só troca ou apaga o que o próprio app escreveu e ninguém mexeu. Um arquivo editado fica, e o novo ganha um número. A lista do que foi escrito fica junto do banco, não no drive.
- Pasta renomeada continua sendo a da reunião. Pasta apagada só volta se a reunião mudar.
- As de um projeto ficam em uma subpasta com o nome dele. Se já existe uma pasta com esse nome, é ela que vale, e continua sendo da pessoa. Uma que a pessoa renomeou continua sendo a do projeto. Só some a que o app criou e ficou vazia.
- Cada reunião fica na pasta geral em que nasceu até a pessoa pedir para levar.
- Drive fora do ar: espera, sem relógio. Tenta ao abrir o app, quando algo muda, quando a rede volta e quando a pasta reaparece.

**Capturas e gravações.** Se a pasta geral recusar, vão para este Mac com um aviso. Uma captura cuja pasta própria sumiu vai para a geral.

**Levar os arquivos** (`StorageMoving`). Copia, compara e só então apaga: reuniões e notas que o app escreveu, e capturas que estão no app. O resto fica. Se algo não puder ir, continua onde estava e a mensagem diz quantos.

Os contratos são `StorageLocating`, `StorageMoving` e `AppSettings.folder(for:)`, em `NocthlyCore`.

## Primeiro uso

Três passos de menos de um minuto. Cada um tem uma ação e tudo pode ser pulado.

1. **"Eu moro aqui em cima."** O rosto acorda e mostra o atalho em teclas grandes, que descem junto com as da pessoa. Apertar o atalho leva ao próximo passo: ela aprende fazendo. Clicar nas teclas grava outro atalho ali mesmo. Embaixo, uma linha de texto com o cursor piscando e quatro palavras: "Seu cursor fica aí."
2. **"Encontrei o Claude neste Mac."** O app já procurou os CLIs instalados e o modelo do aparelho. O que está pronto ganha um visto, um depois do outro, e um botão usa o melhor. O que falta aceita uma chave colada ali mesmo: um campo só, que reconhece de quem ela é, guarda, testa e vira o visto. Uma chave recusada não fica guardada. Se o formato não diz de quem é, um clique no logo responde. Com o programa instalado e sem login, o app copia o comando, abre o Terminal e percebe quando a pessoa entrar. Sem nada no Mac, o título diz isso e o campo é o centro da tela.
3. **"O que mais posso fazer?"** Ouvir reuniões, ver a tela e saber da agenda. Cada um pede a permissão com o guia abaixo e o botão vira um visto. "Começar" está sempre disponível: o painel se recolhe no notch e o rosto aparece ali por um instante.

- O botão de cada passo fica no mesmo lugar nos três: dá para passar sem mover o ponteiro. "Pular" sai na hora, sem pergunta. "Voltar", Esc, ⌘[ e dois dedos para o lado voltam um passo.
- O primeiro uso também não pega o teclado, ou a promessa do primeiro passo seria mentira. O atalho é global, e as teclas da tela descem pelo estado dos modificadores (`NSEvent.modifierFlags`), que não pede permissão nem diz o que foi digitado. Só o campo da chave o recebe, com um clique.
- Não pergunta o que dá para saber: o nome vem da conta do Mac e o idioma vem do sistema.
- O passo fica guardado. Se o macOS fechar o app no meio, ele volta no mesmo lugar.
- A ocultação é testada sozinha assim que houver permissão de tela, e só fala se o resultado for ruim.

## Permissões

O app pede na hora em que a pessoa usa o recurso, uma por vez, e espera sem travar o resto. O pedido tem cinco estados: parado, pedindo, esperando os Ajustes do Sistema, permitido e bloqueado (`PermissionPhase`).

Qualquer tela pede com uma chamada, que só volta quando o assunto está resolvido, mesmo que a tela tenha sumido no caminho:

```swift
if await services.permissionCenter.ask(.microphone, .systemAudio) { … }
NPermissionPrompt([.screenRecording], text: L("Ver a tela da reunião", "See the meeting's screen"), in: services)
```

Enquanto o macOS pergunta, o painel se recolhe para não cobrir o aviso e o notch mostra o que está sendo pedido. Depois ele volta para onde a pessoa estava.

| Recurso | Permissão | Como |
|---|---|---|
| Ouvir reuniões | Microfone e Áudio do Sistema | Dois avisos do macOS em sequência, mostrados como dois pontos: "Você" e "Os outros" |
| Falar em vez de digitar | Microfone | Aviso do macOS, no primeiro clique no microfone do campo |
| Capturas, reunião vista na tela, autoteste de ocultação | Gravação de Tela | Aviso do macOS e uma chave nos Ajustes do Sistema, com o guia. Sem ela, dá para capturar uma janela ou tela pelo seletor do macOS |
| Agenda | Calendário | Aviso do macOS, pedido na agenda vazia |
| Lembretes | Lembretes | Aviso do macOS, ao salvar o primeiro |
| Música, Spotify, TV, QuickTime Player e VLC, só no caminho oficial do player | Automação | Aviso do macOS, no primeiro comando. Ver spec 15 |

A transcrição da Apple usa o `SpeechAnalyzer`, que não pede a permissão de Reconhecimento de Fala. Ela não existe no app.

| O que o app usa | Documentado pela Apple? |
|---|---|
| Pedir e ler Microfone (`AVAudioApplication`), Calendário e Lembretes (`EKEventStore`), abrir no login (`SMAppService`, que também abre a página certa) | Sim |
| Pedir a Gravação de Tela (`CGRequestScreenCaptureAccess`) | Sim |
| Saber agora se ela foi dada, pelo nome das janelas dos outros apps | Não. Sem janela para olhar, vale `CGPreflightScreenCaptureAccess`, que é documentada mas repete a primeira resposta até reabrir o app |
| Saber do Áudio do Sistema | Não há consulta. Iniciar a captura é o caminho documentado |
| Abrir uma página dos Ajustes do Sistema (`x-apple.systempreferences:`) | Não. São tentados dois endereços, e o guia e os textos dizem o caminho por escrito |
| Saber na hora que uma permissão mudou (`com.apple.tcc.access.changed`) | Não. Só adianta: sem o aviso, o app confere a cada segundo durante um pedido e quando a pessoa volta dos Ajustes |

**O guia** (`NocthlyNotch/Guide`). Quando é preciso ir aos Ajustes do Sistema, um cartão preto sai do notch, se encosta na janela deles e acompanha se ela se mexer. Ele mostra uma réplica da linha do Nocthly com a chave ligando três vezes e uma frase: "Ligue o Nocthly". Quando a permissão chega, a chave vira um visto, o cartão volta para o notch, os Ajustes se fecham se foi o app que abriu, e o painel volta de onde parou.

- O cartão fica ao lado da janela, na altura da lista: à direita, à esquerda, embaixo ou, sem espaço, sobre a barra lateral. Nunca sobre as chaves.
- Ele some enquanto a senha ou o Touch ID estão na tela, quando outro app está na frente e quando a janela fecha. Olha a janela 4 vezes por segundo, e a cada quadro só enquanto ela se mexe. Sem pedido em curso, nada roda.
- Depois de 12 s sem resultado ele diz o que fazer se o Nocthly não estiver na lista, e depois de 32 s, se a chave já estiver ligada por outra cópia do app.
- Quem vai para outro app sem ligar a chave não recebe o painel de volta por cima dele.

**Gravação de Tela.** O app pede primeiro, e o botão do próprio aviso leva aos Ajustes. Só se nada aparecer em 2 segundos ele abre a página. O estado é lido pelo que o app consegue ver (nomes de janelas de outros apps), porque a resposta oficial fica velha até reabrir o app. "Reabrir" só é oferecido quando a permissão foi dada e a captura ainda falha. Se o macOS fechar o app, ele abre de novo na mesma tela.

**Áudio do Sistema.** Não tem consulta: iniciar a captura é o que mostra o aviso. Quem inicia é uma segunda cópia do app, que sai em seguida. Ver spec 07.

**Negado.** A linha mostra "Bloqueado" e o botão "Abrir Ajustes", que chama o guia.

**Ajustes > Privacidade.** Uma linha por permissão: para que serve em duas ou três palavras, o estado de agora e uma ação.

## Apple

- Calendário e Lembretes por EventKit.
- App Intents para Atalhos, Siri e Spotlight: abrir o Nocthly, perguntar ao assistente, criar nota, capturar, gravar. Rodam em segundo plano (o padrão de `supportedModes`), para o painel não trazer o app à frente. Não há Serviços nem endereço próprio (`nocthly://`).

## Idioma

`L("pt", "en")` no ponto de uso. A raiz da interface usa o idioma como identidade para redesenhar ao trocar. Datas e números usam `AppLanguage.current.locale`. Textos de permissão ficam em `InfoPlist.xcstrings`.
