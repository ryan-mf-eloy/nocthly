# Privacidade

[Read in English](PRIVACY.md)

O que o Nocthly faz com os seus dados, como o código faz hoje. São fatos, não um documento jurídico. Detalhes em [specs/11-privacidade-e-seguranca.md](specs/11-privacidade-e-seguranca.md).

O Nocthly não tem servidor, conta nem telemetria. Quem faz o app não recebe nada do seu Mac.

## O que fica guardado, e onde

Tudo fica no seu Mac, na sua pasta de usuário.

| O quê | Onde |
|---|---|
| Conversas e o que você fez nos cartões delas, notas, reuniões com transcrição e resumo, projetos, jargões, memórias e o texto do que você deu como conhecimento, a lista de capturas e a do que você copiou | `~/Library/Application Support/Nocthly/nocthly.sqlite` |
| Cópias dos arquivos que você anexa às perguntas, imagens das notas e das reuniões, o áudio das reuniões se você escolher guardar (vem desligado), imagens que você copiou e a imagem da página de um link copiado, uma gravação em curso ou que uma queda deixou | Pastas ao lado desse arquivo |
| Seus ajustes, com o seu nome, como te chamam, o que você faz, as suas preferências e instruções ao assistente, e os apps cujas chamadas você silenciou | `settings.json`, na mesma pasta |
| Capturas e gravações, e uma cópia de cada reunião em arquivos | A pasta que você escolheu. `~/Pictures/Nocthly`, se não mudar |
| Uma cópia própria das conversas respondidas por um programa de linha de comando (`claude`, `codex` ou `agy`), como quando você o usa no Terminal | A pasta desse programa. O Nocthly não a lê nem apaga |
| Chaves dos serviços de IA e de transcrição, o acesso às suas conexões e agendas | As Chaves do Mac, em um item só, `app.nocthly`. Ficam na memória enquanto o app está aberto |

- Só o seu usuário lê o banco e a pasta em que ele está. O Nocthly não os cifra: quem cifra o disco é o FileVault, nos Ajustes do Sistema.
- Os backups do Mac os incluem, e as Chaves também.
- O assistente pergunta antes de guardar uma memória, a não ser que você o deixe guardar sozinho em Ajustes > Assistente. Mesmo assim ele pergunta quando algo veio de fora da conversa ou parece íntimo, o que não é uma garantia.
- O que você copia só é guardado se você ligar. Some depois de 30 dias, ou do prazo que escolher, a não ser que você fixe. Senhas ficam de fora até onde dá para reconhecê-las, o que não é uma garantia.
- Em uma tela sem notch, o macOS avisa o Nocthly quando algo é rolado, para abri-lo puxando o topo. Ele olha só o movimento e o ponteiro, e não guarda nada. Ajustes > Geral desliga.
- Cada reunião guarda o idioma e, quando é de um evento da agenda, uma cópia do identificador, nome, horário, agenda e cor dele. As notas escritas durante um evento também. Somem com a reunião e a nota.
- As reuniões ficam até você apagar, ou por 30 dias, 90 dias ou 1 ano, se escolher assim em Ajustes > Reuniões.
- Os arquivos que você anexa saem junto com a conversa. Arquivos e pastas dados como conhecimento ficam onde estão: o Nocthly guarda só o texto que leu neles.
- As skills que você escreve ou adiciona são copiadas para uma pasta `Skills` ao lado do banco. O Nocthly também lê as que outros assistentes guardam em `~/.agents/skills` e `~/.claude/skills`, sem mudá-las, e só usa uma depois que você a liga. Os scripts de uma skill nunca são executados.
- Para conectar um cofre do Obsidian, o Nocthly lê a lista de cofres que o Obsidian guarda e, no que você escolher, as configurações do plugin Local REST API. A chave vai para as Chaves do Mac.
- O que você fala em um campo não é gravado. O que está tocando não é guardado.

## O que sai do Mac

| O quê | Para quem | Quando |
|---|---|---|
| Suas perguntas e os trechos de notas, reuniões, conhecimento e ferramentas necessários para responder | O serviço de IA que você escolheu, ou o programa de linha de comando dele | Quando você pergunta |
| O que você cita com "@": o texto daquela nota, reunião, evento, projeto ou skill | O serviço de IA que você escolheu, ou o programa de linha de comando dele | Quando você envia a pergunta |
| O nome e a descrição das skills ligadas, e as instruções da que ele usar | O serviço de IA que você escolheu, ou o programa de linha de comando dele | Os nomes, em toda pergunta; as instruções, quando ele lê a skill |
| Os arquivos que você anexa. PDF vai inteiro para Claude, OpenAI e Gemini, áudio e vídeo vão inteiros só para o Gemini, e o resto vai como texto e imagens lidos neste Mac | O serviço de IA que você escolheu, ou o programa de linha de comando dele | Quando você envia a pergunta |
| Seu nome, o que você faz, suas preferências, jargões e memórias, e os títulos do seu conhecimento | O serviço de IA que você escolheu | Em toda pergunta e nas respostas em reuniões. As memórias, só com a memória ligada, e o que é de um projeto, só nele |
| O que você fez em um cartão, como aprovar um pull request | O serviço de IA que você escolheu | Com a sua próxima mensagem naquela conversa |
| A transcrição inteira, o título e os convidados, e o texto que há nas imagens | O serviço de IA que você escolheu | No fim de cada reunião, para escrever o resumo |
| Trechos da transcrição e imagens do que os outros compartilham | O serviço de IA que você escolheu | Durante a reunião, para ideias ao vivo e sugestões de resposta, com esses ajustes ligados, e quando você pergunta sobre ela |
| Trechos das suas notas, de outras reuniões e das ferramentas que ajudem a responder | O serviço de IA que você escolheu | Durante a reunião, quando alguém chama você pelo nome, sem você pedir, com "Avisar quando chamarem você" ligado |
| Pedidos às ferramentas | O serviço que você conectou | Quando o assistente usa, ou quando você usa um botão de um cartão e confirma. Para sugerir uma resposta na reunião, ele só lê |
| O áudio da reunião, dos dois lados, o idioma e até 100 nomes e termos para acertar a grafia | Deepgram ou ElevenLabs | Só se você escolher um deles em Ajustes > Reuniões, com a sua própria chave. A confirmação de cada reunião diz qual |
| Pedidos dos seus eventos, os que você manda criar e as suas respostas a convites | Google ou Microsoft | Só para as agendas em que você entrou em Conexões > Agendas. Criar e responder, só com a sua aprovação, e convidados e quem convidou são avisados, como esses serviços fazem |
| Arquivos | A nuvem de um drive, pelo app dele | Só se você escolher uma pasta em um drive |
| Um item copiado | O serviço de IA que você escolheu | Só quando você pergunta sobre ele |
| O endereço de um link que você copiou, sem os códigos de rastreio | O site daquele link | Quando ele aparece no histórico de copiados, com o histórico e a prévia dos links ligados |

Com o modelo da Apple que roda no aparelho, as respostas são feitas no seu Mac. Escolhido em Ajustes > Inteligência para reuniões, resumos e tarefas pequenas, ele deixa aqui também o texto das reuniões, a não ser que você pergunte sobre ele a outro modelo.

Estes pedidos não levam nada seu além da chave ou do login daquele serviço, mas quem os recebe vê o seu endereço IP, como em qualquer site:

- a lista de modelos do seu serviço de IA;
- as suas conexões, quando o Nocthly abre ou a rede volta, para entrar e perguntar quais ferramentas elas têm;
- de quem é a conta, perguntado a um serviço que você acabou de conectar;
- os modelos de fala, da Apple ou, com o motor multilíngue, da Hugging Face;
- as imagens nos resultados de um serviço conectado;
- a capa de uma música, do Spotify, só quando o app pergunta ao próprio Spotify o que toca, porque o caminho comum não diz ou você escolheu só os oficiais;
- a página de versões no GitHub, só quando você aperta "Procurar atualização".

O áudio das reuniões é transcrito no seu Mac e fica nele, a não ser que você escolha um serviço na nuvem para isso. A Deepgram recebe o pedido de não guardá-lo. A ElevenLabs pode guardar: só clientes empresariais dela desligam isso. O que você fala em um campo é sempre transcrito no seu Mac. Uma gravação anexada a uma pergunta vai para o Gemini, e para qualquer outro modelo ela é transcrita aqui.

A visita ao site de um link copiado não leva cookies nem conta, mas o site vê o seu endereço IP, como em qualquer visita. Links com código, login ou convite não são abertos, até onde dá para reconhecê-los, o que não é uma garantia.

Cada serviço de IA e cada conexão trata o que recebe conforme os próprios termos.

## O que o macOS pergunta

Microfone, áudio do sistema, gravação de tela, calendários, lembretes, um drive, as pastas Mesa, Documentos e Downloads (para arquivos que você anexa ou dá como conhecimento), o que outros apps copiam e, em um caso, o controle do Música, do Spotify, do TV, do QuickTime Player ou do VLC. O microfone serve às reuniões, às gravações e a falar em vez de digitar. Cada permissão é pedida quando você usa o que precisa dela, nenhuma é obrigatória, e Ajustes do Sistema > Privacidade e Segurança a retira.

## Levar os seus dados

**Ajustes > Privacidade > Exportar tudo** escreve reuniões, notas, conversas com os arquivos delas, itens copiados, projetos, jargões, memórias e as suas skills em uma pasta nova, onde você escolher, em Markdown e JSON. Do conhecimento vão a lista e os textos que você escreveu: arquivos e pastas são seus e continuam onde estão. As suas chaves de IA nunca vão. Há outros caminhos:

- **Reuniões:** cada uma que termina vira uma pasta com notas, transcrição e imagens, em Markdown e PNG, a não ser que você desligue em Ajustes > Onde guardar.
- **Notas:** escolha uma pasta em Ajustes > Notas e elas ficam lá em Markdown.
- **Capturas:** já são arquivos comuns.
- **O próprio banco de dados:** encerre o Nocthly e copie `~/Library/Application Support/Nocthly`. O banco é SQLite, que muitos programas abrem.

## Apagar

Ajustes > Privacidade > Apagar dados, por tipo ou tudo, depois de dizer quantos itens somem.

"Tudo" apaga conversas, reuniões, notas, as capturas da lista, conexões e agendas com o acesso delas, o que você copiou, o que o assistente sabe sobre você e projetos. **Ficam:**

- as capturas e as pastas de reuniões na sua pasta, que são arquivos seus;
- as chaves dos serviços de IA, que você remove em Ajustes > Inteligência, e as dos de transcrição, em Ajustes > Reuniões;
- os seus ajustes, com o seu nome e as suas preferências;
- os arquivos originais que você deu como conhecimento;
- as conversas que um programa de linha de comando guardou na pasta dele.

Para não deixar nada: apague tudo, remova as chaves, encerre o app e apague `~/Library/Application Support/Nocthly`, o app e os arquivos que não quer mais. O que o `claude`, o `codex` ou o `agy` guardou se apaga em cada um deles. Isso não alcança backups nem o que já foi enviado a outros serviços.

## As outras pessoas nas suas reuniões

Antes de cada reunião o Nocthly pede que você confirme que as pessoas sabem, e tem um aviso pronto para colar. Ele não tem como saber se você avisou. Em muitos lugares, gravar ou transcrever sem avisar, ou sem todos concordarem, é contra a lei. Essa responsabilidade é sua.

## Para quem publica o app

Esta página não é orientação jurídica, e **nenhum advogado revisou esta página nem o app**. Antes de divulgar, peça a revisão de:

- **Consentimento para gravar e transcrever:** as regras de cada país ou estado, se a confirmação e o aviso pronto bastam, e o caso de empregados e menores de idade.
- **LGPD (Brasil) e GDPR (Europa):** quem é o controlador dos dados das outras pessoas da chamada, a base legal, o envio a serviços de IA no exterior, como as pessoas exercem os direitos delas, e se vale a exceção do uso pessoal.
- **Vozes e rostos:** se separar quem fala e guardar imagens da tela compartilhada contam como dado biométrico ou sensível.
- **Ocultação das capturas:** como ela é apresentada, diante da transparência que se espera em uma chamada, prova ou entrevista.
- **Termos e marcas:** os termos de cada serviço de IA e conexão, e o uso dos nomes e logos deles.
- **Contato:** quem responde às dúvidas de privacidade, e como.
