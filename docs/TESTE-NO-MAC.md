# Teste no Mac

O CI compila, testa e fotografa o app em um Mac virtual. Ele não tem notch, microfone, chamadas, suas contas nem tela de 120 Hz. Este roteiro cobre o que só um Mac de verdade mostra. Reserve cerca de uma hora e meia, ou faça uma seção por dia.

Para cada item, anote **ok**, **falhou** (com o que apareceu) ou **não testei**. O que passar vira `pronto` no [ROADMAP](ROADMAP.md).

## Antes

1. Baixe `Nocthly.app.zip` do CI (aba Actions, execução mais recente, artefato `app`) ou abra `Nocthly.xcodeproj` no Xcode 26 e rode.
2. Baixado do CI, o app não é notarizado. Abra uma vez, depois vá em Ajustes do Sistema > Privacidade e Segurança > **Abrir Mesmo Assim**.
3. Para as permissões não serem pedidas de novo a cada versão, assine com um certificado seu: `scripts/make-signing-cert.sh` explica e cria um.

### Chaves

- [ ] Com chaves ou conexões salvas pela versão anterior, abra esta: se o Mac precisar perguntar, o notch avisa antes, com **Continuar**. Aparece uma janela só.
- [ ] Responda com **Permitir**. Feche o app, abra de novo, use o assistente e as conexões: nenhuma janela.
- [ ] Na próxima versão, negue: nada pergunta de novo, e Ajustes > Inteligência e Conexões mostram **Continuar**. Apertar e aceitar traz tudo de volta.

## 1. Notch (5 min)

- [ ] Fechado, não dá para distinguir o app do notch: sem borda, sem sombra, sem linha cinza embaixo.
- [ ] `⌃⌥N` abre na hora e fecha igual. Aperte várias vezes seguidas, no meio da animação: ela muda de direção sem pular.
- [ ] A animação é lisa a 120 Hz, no fundo preto e no gradiente (Ajustes > Aparência).
- [ ] Digitando em outro app, abrir o painel, trocar de aba e apertar botões não tira o cursor de lá: continue digitando.
- [ ] Clicar em um campo do painel (ou `⌃⌥P`) leva o teclado para ele. Enviar, `Esc` ou clicar fora devolve o teclado ao app anterior, sem o painel piscar.
- [ ] Dois dedos no trackpad, com o painel aberto: para os lados troca de aba ou volta de um detalhe, para cima fecha, e a pinça também fecha. O conteúdo acompanha os dedos, e as listas continuam rolando.
- [ ] **Puxar para abrir.** Fechado, com o ponteiro sobre o notch, na barra de menus, dois dedos para baixo: a borda desce junto, há um toque leve no trackpad quando já basta, e soltar abre. Soltar antes desfaz. Para os lados e para cima, nada. Repita com a rolagem natural invertida.
- [ ] Os menus e ícones ao lado do notch continuam clicáveis. Clicar no próprio notch também abre.
- [ ] Digite em outro app, abra puxando e continue digitando: as letras seguem indo para lá.
- [ ] Monitor externo sem notch, com Ajustes > Geral > Tela em "Do ponteiro": puxar no meio da barra de menus dele abre ali.
- [ ] Clique em campos vazios (novo projeto, título de reunião, busca, chave): o texto de exemplo aparece inteiro, na linha certa, e some na primeira tecla, também com acento.
- [ ] Cliques fora do painel chegam ao app de trás. Clique ao lado do notch fechado também chega à barra de menus.
- [ ] Com um monitor externo: aparece na tela certa, e desconectar o cabo com o painel aberto não o perde.
- [ ] Em tela cheia (vídeo, apresentação) o painel abre por cima e some ao fechar.
- [ ] `⌃⌥⌘N` esconde tudo na hora.

## 2. Ocultação (8 min)

- [ ] Ajustes > Privacidade > **Testar**. Anote o resultado e a versão do macOS.
- [ ] Zoom: compartilhe a **tela inteira**, abra o painel, e confira em outro aparelho que ele não aparece. Repita compartilhando só uma janela.
- [ ] O mesmo no Google Meet (Chrome e Safari) e no Microsoft Teams.
- [ ] `⌘⇧3`, `⌘⇧5` com gravação e o QuickTime não mostram o painel.
- [ ] Durante o compartilhamento: abra menus, confirmações, o editor de notas e a barra de busca. Nada disso aparece.
- [ ] Um seletor de arquivo (Ajustes > Notas > Pasta) avisa antes de abrir durante a reunião.
- [ ] Os pontos laranja e roxo do macOS continuam visíveis. É esperado: nenhum app pode escondê-los.

## 3. Reunião (10 min)

Faça uma chamada com outra pessoa, ou com você em outro aparelho, e **avise que está transcrevendo**.

- [ ] Ao entrar na chamada, o Nocthly percebe e pergunta. Nada é ouvido antes de você confirmar.
- [ ] O aviso traz a logo do app, colorida: Zoom, Teams, FaceTime e um Meet no navegador, com e sem evento na agenda.
- [ ] Feche o aviso, saia da chamada e volte: ele não aparece de novo. Silencie um app pelo próprio aviso e desfaça em Ajustes > Reuniões > Mais.
- [ ] **Antes da reunião** (aguardando teste no Mac). Crie um evento para daqui a 12 min, com link do Meet ou do Zoom: 10 min antes o notch cresce um pouco, mostra o título e o tempo, e volta sozinho. Passe o ponteiro: "Entrar" aparece e o aviso fica. O clique abre Reuniões.
- [ ] (aguardando teste no Mac) Ajustes > Reuniões > Avisar antes da reunião: ligue 5 e 15 e receba os dois; "Não" cala tudo. Cancele, mude de horário e recuse um evento: só o que vale é avisado, uma vez. Com o Mac bloqueado na hora, o aviso vem ao desbloquear, com os minutos certos.
- [ ] Pergunte algo sobre a reunião e feche o painel na mesma hora: o notch pensa, um aviso traz a resposta, e "Ver na reunião" abre nela.
- [ ] As permissões de Microfone e de Áudio do Sistema aparecem uma vez, com o motivo.
- [ ] Você e as outras pessoas aparecem separados na transcrição. As primeiras palavras vêm em cerca de 1 segundo e o texto se firma em cerca de 2, sem pular na tela. Compare com o Granola, em português e em inglês, e anote.
- [ ] Alguém diz o seu nome com uma pergunta: o aviso cai do notch com uma sugestão de resposta.
- [ ] Quando outra pessoa compartilha a tela, as imagens aparecem sozinhas em até 15 s, uma por slide, só com a área compartilhada e sem o Nocthly. Quando **você** compartilha, nenhuma é tirada. Repita no Zoom, no Meet e no Teams, e anote qual falhou.
- [ ] Só câmeras, por alguns minutos, com e sem o chat aberto: nenhuma imagem.
- [ ] Com a janela da reunião escondida ou em outro Space, o painel diz que as imagens estão em pausa. De volta, seguem.
- [ ] Sem a permissão de Gravação de Tela, a reunião segue sem aviso e sem o macOS perguntar nada. Dada a permissão, as imagens começam.
- [ ] Apagar uma imagem durante a reunião: ela não volta enquanto o slide continua na tela.
- [ ] Ajustes > Onde guardar mostra os drives instalados neste Mac, sem o macOS perguntar nada. Escolha um: agora ele pergunta, com o motivo. Permita: a pasta da reunião aparece no drive, com imagens, notas e transcrição.
- [ ] Google Drive: a pasta foi criada dentro de "Meu Drive".
- [ ] Encerre o app do drive ou saia da conta e tire uma captura: ela fica neste Mac, com aviso. Volte a entrar: as reuniões que faltavam aparecem.
- [ ] Troque de pasta e aceite levar os arquivos: capturas e reuniões continuam abrindo no app, e o que era seu na pasta antiga ficou lá.
- [ ] (aguardando teste no Mac) O consentimento abre com o idioma da última reunião. Troque: a próxima já vem com o novo.
- [ ] (aguardando teste no Mac) No meio da reunião, clique nas duas letras ao lado da onda e troque o idioma, com alguém falando: nada se perde nem se repete, dos dois lados. Repita com um idioma ainda não baixado (a porcentagem aparece) e com a Deepgram ou a ElevenLabs, se tiver.
- [ ] (aguardando teste no Mac) Uma chamada da agenda vem com o nome, as pessoas e a cor do evento. Uma ligação de outro app durante esse evento fica "Fora da agenda". Troque o evento antes, durante e depois: a escolha fica.
- [ ] (aguardando teste no Mac) O cabeçalho da reunião ao vivo cabe com um título comprido, o evento, o projeto e o idioma. Na lista, as soltas se distinguem sem chamar atenção.
- [ ] (aguardando teste no Mac) Na próxima reunião de uma série, o Início e a lista oferecem as anteriores.
- [ ] Encerrar gera resumo, decisões e tarefas. Uma tarefa vira lembrete no app Lembretes.
- [ ] Nuvem, se você tiver chave da Deepgram ou da ElevenLabs: Ajustes > Reuniões > Transcrição. A confirmação da reunião diz para onde o áudio vai. Desligue o Wi-Fi no meio: o Mac continua sozinho, avisa e não perde palavras.
- [ ] Trocar de fone no meio da chamada não para a transcrição.
- [ ] Português e inglês misturados: teste o motor multilíngue (Ajustes > Reuniões; baixa cerca de 860 MB, e quem já o usava baixa de novo a parte que mudou).

## 4. IA e contas (8 min)

- [ ] Chave de API: cole, pergunte algo, veja a resposta correr. A chave se salva sozinha ao colar, ganha um visto e não aparece mais.
- [ ] `claude`, `codex` ou `agy` instalados e logados: aparecem como prontos e respondem. O uso conta na sua assinatura.
- [ ] Sem login, **Entrar** copia o comando e abre o Terminal, nunca uma tela de login própria. Depois de entrar, a linha fica pronta sozinha.
- [ ] Busque "obsidian" nos Ajustes: a linha certa aparece e acende.
- [ ] "Crie um lembrete para amanhã às 9h" pede aprovação antes.
- [ ] Notion, Granola, Linear e Higgsfield: um clique, login no navegador, volta sozinho. Pergunte algo que esteja lá e veja o widget.
- [ ] Atlassian, Todoist, ClickUp, Airtable, Sentry, Intercom e Stripe, os que você usar: o mesmo. O login de cada um nunca foi testado com uma conta de verdade.
- [ ] **GitLab, PostHog, Superhuman e vidIQ** (aguardando teste no Mac): um clique, login, e a conta certa aparece na linha. No GitLab, abra um merge request de teste: aprove, comente, mescle, feche; cada um pede permissão. No PostHog, "usuários ativos por dia" vira um gráfico e ler não pergunta nada. No Superhuman (plano Business), anote se os e-mails viram cartões e se "Arquivar" e "Excluir" aparecem. No vidIQ, cada pergunta gasta créditos.
- [ ] **GitHub de dois jeitos** (aguardando teste no Mac): crie o app pelo guia ([GITHUB](GITHUB.md)) e entre; adicione outra conta e veja o navegador perguntar qual. Depois "Usar um token". Uma conexão antiga por token continua funcionando sem mexer em nada.
- [ ] GitLab da empresa (aguardando teste no Mac), se você tiver: cole `gitlab.empresa.com` no campo.
- [ ] Uma ferramenta que pede mais permissão do que o primeiro login deu: o Nocthly pede para entrar de novo e a chamada funciona depois.
- [ ] Cole um comando com dois cabeçalhos: os dois chegam ao servidor.
- [ ] Feche o app no meio de uma resposta e abra de novo: a conversa diz que ela foi interrompida.
- [ ] No esforço máximo, o seletor continua animado no chat, com o menu fechado. Com o painel fechado ou "Reduzir movimento", para.
- [ ] (aguardando teste no Mac) O esforço máximo de cada Gemini tem o seu desenho de partículas, no seletor e no chip: Carbon, Neon, Helium, Hydrogen, Flash, Flash-Lite e Pro. O nome continua legível e o movimento é fluido.
- [ ] **Arquivos.** Anexe por botão, arrastando e colando: um PDF, um Word, uma planilha, uma foto HEIC e um áudio. Pergunte sobre cada um. Troque de modelo e veja a nota em cada arquivo. Uma pasta e um `.pages` são recusados com explicação.
- [ ] **Voz.** Clique no microfone do campo, no início e no assistente: o texto aparece enquanto você fala, e nada é enviado sozinho. `Esc` desiste. Teste durante uma reunião transcrita e com AirPods.
- [ ] **Duas contas** do Google no Gmail: o navegador deixa escolher, as duas aparecem com o endereço, e a aprovação de um envio diz a conta. Conecte a mesma conta de novo: o app diz que já estava. Remova a primeira e continue uma conversa que usava a segunda.
- [ ] **Agendas.** Conexões > Agendas > Google ou Outlook: adicione a conta em Contas de Internet e ela aparece sozinha no Nocthly. Esconda uma agenda e veja o início mudar. Com o app registrado ([AGENDAS](AGENDAS.md)), entre direto e responda a um convite: vou, talvez, não vou.
- [ ] **Criar evento.** Peça "marque uma revisão amanhã às 10h com fulano, com link": a aprovação mostra o evento, e ele aparece no Google ou no Outlook uma vez só. Peça um evento numa agenda que não existe: a resposta diz isso, e não fala em MCP.
- [ ] **Ações.** Em um repositório de teste do GitHub: aprove, peça mudanças, comente, feche e reabra. Fazer merge pede uma chave com essa permissão. Linear ou ClickUp: mude o status. Gmail: "Responder" só cria um rascunho. Toda ação mostra o que vai acontecer e em qual conta antes de acontecer.
- [ ] **Ajustes > Assistente.** Preencha nome e o que você faz, mude o tom, arraste uma pasta para Conhecimento e pergunte algo que esteja nela. Crie um jargão, diga como ele soa e fale-o em uma reunião. Diga "lembre que prefiro reuniões de manhã", aprove e use Desfazer.
- [ ] **Dois cofres do Obsidian** (aguardando teste no Mac): com o plugin Local REST API nos dois, conecte um e depois "Adicionar conta" para o outro. Se usam a mesma porta, o guia diz qual trocar. Pergunte algo que só está em um deles.
- [ ] **Figma** (aguardando teste no Mac): entre com um token e cole o link de um quadro na conversa. Ele descreve o desenho; comentar pede permissão.
- [ ] **Agendas compartilhadas do Google** (aguardando teste no Mac): em Conexões > Agendas, todas aparecem com a cor delas, e os eventos entram em Reuniões. Uma que faltar entra pelo endereço.
- [ ] **Agenda** (aguardando teste no Mac): troque entre Próximas, Dia, Semana e Mês, vá e volte no tempo, abra um evento. Feche e abra: a visão é a mesma.
- [ ] **Skills** (aguardando teste no Mac): em Ajustes > Assistente > Skills, escreva uma e arraste outra. Peça algo que ela resolve: a conversa diz que a skill foi lida.
- [ ] **"@"** (aguardando teste no Mac): digite "@" e escolha uma nota com as setas e Return. Ela vira uma peça só: o cursor pula por cima e apagar leva inteira. Envie e clique nela. Teste com acentos e com o teclado de emoji aberto.
- [ ] Um servidor customizado, se você usa.

## 5. Notas e capturas (9 min)

- [ ] Digite, use `/`, `[[`, `⌘B`, cole uma imagem, marque uma tarefa. Acentos e o teclado de emoji funcionam.
- [ ] (aguardando teste no Mac) Comece uma nota durante uma reunião da agenda: o evento aparece acima do texto. Tire-o: ele não volta.
- [ ] Feche o painel no meio de uma frase e abra de novo: nada se perdeu.
- [ ] Espelho em uma pasta do Obsidian: editar de um lado aparece do outro.
- [ ] `⌃⌥4`: área, janela (espaço) e tela. Desenhe, desfoque, copie, salve.
- [ ] `⌃⌥5`: grave 10 segundos com microfone e áudio do sistema, corte o começo, confira o som.
- [ ] Antes de dar a Gravação de Tela, em uma captura: **Escolher só desta vez** abre o seletor do macOS e a captura sai. Anote se ele pediu a permissão mesmo assim.
- [ ] Grave por uns 20 segundos e encerre o Nocthly à força. Ao abrir de novo, "Vídeo recuperado" aparece e o vídeo toca quase até o fim.
- [ ] Ajustes > Privacidade > **Exportar tudo**: a pasta nova tem reuniões, notas, conversas e copiados que abrem.

## 6. Copiados (5 min)

- [ ] `⌃⌥V` > **Guardar o que eu copio**. Anote se o macOS perguntou algo, e o quê.
- [ ] Copie um texto do Safari, um link, uma imagem, um arquivo do Finder e uma célula do Excel ou do Numbers: cada um aparece como ele é, com o ícone do app certo. Clique em um e cole em outro app: sai igual.
- [ ] Copie o link de uma notícia e abra o painel: imagem, título e descrição chegam em um segundo, sem nada se mover. Um link do Google Docs ou de redefinir senha fica só com o endereço. Desligue a prévia nos Ajustes: elas somem na hora.
- [ ] Copie uma senha do app que você usa (Senhas da Apple, 1Password, Bitwarden…), pelo app **e** pela extensão do navegador: ela não aparece. No Senhas da Apple e no Proton Pass, olhe de novo depois de 2 minutos.
- [ ] Copie uma senha digitada em uma nota, longa e misturada: não entra. Uma curta ou feita só de palavras pode entrar: o app não garante essas.
- [ ] Arraste um item para outro app e para a Mesa.
- [ ] Copie algo no iPhone: não entra. É esperado.
- [ ] Bloqueie o Mac, copie e desbloqueie, pause e volte: o que foi copiado nesse meio não entra.

## 7. Projetos (3 min)

- [ ] Início > "…" > **Novo projeto**. Escreva o contexto e mova uma nota, uma conversa e uma reunião para ele.
- [ ] Com ele em uso, pergunte ao assistente sobre algo que está fora: ele não encontra.
- [ ] A próxima reunião da mesma série já vem com o projeto certo, no aviso e no consentimento.
- [ ] A pasta da reunião foi para a subpasta com o nome do projeto. Renomeie o projeto: a pasta acompanha.

## 8. Tocando agora (4 min)

- [ ] Toque algo no Spotify ou na Música: a capa e as barras aparecem ao lado do notch fechado, e somem 8 s depois de pausar.
- [ ] `⌃⌥K`: capa, cor do fundo, linha do tempo que se arrasta, anterior, pausar e próxima. Clicar na capa leva ao app.
- [ ] Um vídeo do YouTube no navegador e um podcast: a capa larga, os botões de 15 s.
- [ ] Ajustes > Tocando agora diz "Todos os apps". Se disser "Música, Spotify, TV e outros", anote a versão do macOS.
- [ ] Com a música tocando e o notch fechado, clique na capa, nas barras e no meio: o player abre. O menu que fica atrás não recebe o clique.
- [ ] Ligue "Só caminhos oficiais", toque algo no app TV e aperte pausar no Nocthly: o macOS pergunta uma vez, e depois aparecem o título e a capa. O navegador some do player.
- [ ] Abrir `⌃⌥K` com o notch fechado, na troca de faixa: nada pisca.

## 9. Leveza (3 min)

- [ ] Monitor de Atividade, com o notch fechado por alguns minutos: CPU perto de 0%, memória abaixo de 150 MB. Repita com os copiados ligados e com música tocando.
- [ ] Para medir melhor, no Terminal:

```bash
NOCTHLY_PERF=1 /Applications/Nocthly.app/Contents/MacOS/Nocthly
```

Mostra o tempo de abertura, o maior intervalo entre quadros, a CPU e a memória, e fecha o app. Com `NOCTHLY_PERF=rest`, só o notch fechado, com o que estiver ligado nos Ajustes.

## 10. Pacote e permissões (4 min)

- [ ] Baixe o DMG (Actions > Release > artefato `dist`), arraste o app para Aplicativos e abra. Anote o que o macOS disse.
- [ ] Com o app desse DMG: Microfone, Áudio do Sistema, Calendário, Lembretes e Gravação de Tela são pedidos e funcionam. O runtime protegido passou a valer sempre, e só um Mac de verdade mostra isso.
- [ ] As perguntas do macOS vêm no idioma do Mac. Repita com o Mac em inglês, se puder.
- [ ] No app Atalhos, as cinco ações do Nocthly aparecem e funcionam, também com o Nocthly fechado.

## O que mandar de volta

A lista marcada, a versão do macOS, o modelo do Mac e, para o que falhou, uma foto da tela com o celular (uma captura de tela não mostraria o painel).
