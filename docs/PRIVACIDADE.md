# Privacidade

[Read in English](PRIVACY.md)

O que o Nocthly faz com os seus dados, como o código faz hoje. São fatos, não um documento jurídico. Detalhes em [specs/11-privacidade-e-seguranca.md](specs/11-privacidade-e-seguranca.md).

O Nocthly não tem servidor, conta nem telemetria. Quem faz o app não recebe nada do seu Mac.

## O que fica guardado, e onde

Tudo fica no seu Mac, na sua pasta de usuário.

| O quê | Onde |
|---|---|
| Conversas, notas, reuniões com transcrição e resumo, projetos, a lista de capturas e a do que você copiou | `~/Library/Application Support/Nocthly/nocthly.sqlite` |
| Imagens das notas e das reuniões, o áudio das reuniões se você escolher guardar (vem desligado), imagens que você copiou, uma gravação em curso ou que uma queda deixou | Pastas ao lado desse arquivo |
| Seus ajustes, com o seu nome, como te chamam e as suas instruções ao assistente | `settings.json`, na mesma pasta |
| Capturas e gravações, e uma cópia de cada reunião em arquivos | A pasta que você escolheu. `~/Pictures/Nocthly`, se não mudar |
| Uma cópia própria das conversas respondidas por um programa de linha de comando (`claude`, `codex` ou `agy`), como quando você o usa no Terminal | A pasta desse programa. O Nocthly não a lê nem apaga |
| Chaves dos serviços de IA e o acesso às suas conexões | As Chaves do Mac, em `app.nocthly` |

- Só o seu usuário lê o banco e a pasta em que ele está. O Nocthly não os cifra: quem cifra o disco é o FileVault, nos Ajustes do Sistema.
- Os backups do Mac os incluem, e as Chaves também.
- O que você copia só é guardado se você ligar. Some depois de 30 dias, ou do prazo que escolher, a não ser que você fixe. Senhas ficam de fora até onde dá para reconhecê-las, o que não é uma garantia.
- As reuniões ficam até você apagar, ou por 30 dias, 90 dias ou 1 ano, se escolher assim em Ajustes > Reuniões.
- O que está tocando não é guardado.

## O que sai do Mac

| O quê | Para quem | Quando |
|---|---|---|
| Suas perguntas, o que você anexa e os trechos de notas, reuniões e ferramentas necessários para responder | O serviço de IA que você escolheu, ou o programa de linha de comando dele | Quando você pergunta |
| A transcrição inteira, o título e os convidados, e o texto que há nas imagens | O serviço de IA que você escolheu | No fim de cada reunião, para escrever o resumo |
| Trechos da transcrição e imagens do que os outros compartilham | O serviço de IA que você escolheu | Durante a reunião, para ideias ao vivo e sugestões de resposta, com esses ajustes ligados, e quando você pergunta sobre ela |
| Trechos das suas notas, de outras reuniões e das ferramentas que ajudem a responder | O serviço de IA que você escolheu | Durante a reunião, quando alguém chama você pelo nome, sem você pedir, com "Avisar quando chamarem você" ligado |
| Pedidos às ferramentas | O serviço que você conectou | Quando o assistente usa, também para sugerir uma resposta na reunião. Ali ele só lê |
| Arquivos | A nuvem de um drive, pelo app dele | Só se você escolher uma pasta em um drive |
| Um item copiado | O serviço de IA que você escolheu | Só quando você pergunta sobre ele |

Com o modelo da Apple que roda no aparelho, as respostas são feitas no seu Mac. Escolhido em Ajustes > Inteligência para reuniões, resumos e tarefas pequenas, ele deixa aqui também o texto das reuniões, a não ser que você pergunte sobre ele a outro modelo.

Estes pedidos não levam nada seu além da chave ou do login daquele serviço, mas quem os recebe vê o seu endereço IP, como em qualquer site:

- a lista de modelos do seu serviço de IA;
- as suas conexões, quando o Nocthly abre ou a rede volta, para entrar e perguntar quais ferramentas elas têm;
- os modelos de fala, da Apple ou, com o motor multilíngue, da Hugging Face;
- as imagens nos resultados de um serviço conectado;
- a capa de uma música, do Spotify, só quando o app pergunta ao próprio Spotify o que toca, porque o caminho comum não diz ou você escolheu só os oficiais;
- a página de versões no GitHub, só quando você aperta "Procurar atualização".

O áudio das reuniões é transcrito no seu Mac e nunca sai dele. Cada serviço de IA e cada conexão trata o que recebe conforme os próprios termos.

## O que o macOS pergunta

Microfone, áudio do sistema, gravação de tela, calendários, lembretes, um drive, o que outros apps copiam e, em um caso, o controle do Música, do Spotify, do TV, do QuickTime Player ou do VLC. Cada permissão é pedida quando você usa o que precisa dela, nenhuma é obrigatória, e Ajustes do Sistema > Privacidade e Segurança a retira.

## Levar os seus dados

**Ajustes > Privacidade > Exportar tudo** escreve reuniões, notas, conversas, itens copiados e projetos em uma pasta nova, onde você escolher, em Markdown e JSON. As suas chaves de IA nunca vão. Há outros caminhos:

- **Reuniões:** cada uma que termina vira uma pasta com notas, transcrição e imagens, em Markdown e PNG, a não ser que você desligue em Ajustes > Onde guardar.
- **Notas:** escolha uma pasta em Ajustes > Notas e elas ficam lá em Markdown.
- **Capturas:** já são arquivos comuns.
- **O próprio banco de dados:** encerre o Nocthly e copie `~/Library/Application Support/Nocthly`. O banco é SQLite, que muitos programas abrem.

## Apagar

Ajustes > Privacidade > Apagar dados, por tipo ou tudo, depois de dizer quantos itens somem.

"Tudo" apaga conversas, reuniões, notas, as capturas da lista, conexões com o acesso delas, o que você copiou e projetos. **Ficam:**

- as capturas e as pastas de reuniões na sua pasta, que são arquivos seus;
- as chaves dos serviços de IA, que você remove em Ajustes > Inteligência;
- os seus ajustes;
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
