# 13 · Copiados

Tudo o que a pessoa copia fica guardado neste Mac e volta com um clique. O que parece senha não entra.

## A tela

Aba própria, entre Capturas e Conexões, e atalho `⌃⌥V`, que abre com o teclado: digitar filtra, as setas escolhem, Return copia e fecha. `⌥Return` copia sem formatação, `⌘P` fixa, `⌘Y` ou espaço mostra grande, `⌘⌫` apaga.

- Cada item aparece como ele é: a imagem, a cor, o link com o site, o nome da página, a imagem dela e o ícone do app de origem, o código em mono, o arquivo com o ícone dele, o texto em até três linhas. Sem rótulo de tipo quando a aparência já diz.
- **Clique copia de novo**, com um sinal curto no próprio item, e devolve o teclado ao app da frente: `⌘V` já cola, com o painel aberto. **Arrastar** leva direto para o outro app. Copiar um item antigo o traz para o topo, sem duplicar.
- Ao passar o ponteiro: fixar, copiar sem formatação (só quando há formatação), perguntar ao assistente, apagar (com desfazer por 6 s).
- Fixados primeiro. Depois, por dia: hoje, ontem, a data.
- Busca no conteúdo, no título da página de um link, no nome do app e no do arquivo. Um filtro por tipo (texto, links, imagens, arquivos, cores), só com os tipos que existem.
- O primeiro uso é uma tela com o que faz, o que nunca guarda e um botão: "Guardar o que eu copio". A tela já diz que o site de um link vê uma visita. Desligado até esse clique, porque o macOS pode perguntar se o app pode ler o que foi copiado, e essa pergunta não pode surgir do nada.
- Pausar por uma hora ou até religar fica no "…". Pausado, a tela diz, com o botão de voltar. A pausa continua depois de reabrir o app.

## O que é guardado

| Tipo | O quê |
|---|---|
| Texto | O texto e, se houver, a formatação (RTF ou HTML), para colar igual |
| Link | O endereço e o título, se o app mandou. O que o site diz da página e a imagem dele, se a prévia estiver ligada |
| Imagem | O PNG ou o formato original, até 20 MB |
| Arquivos | Os caminhos, não o conteúdo |
| Cor | `#RRGGBB` escrito ou uma cor do sistema |

No banco (`clip`), com o conteúdo pesado em arquivos na pasta de dados do app, só legíveis pelo usuário. Limites: 30 dias (ajustável: 1, 7, 30 dias ou sem prazo) e 1.000 itens; os fixados não vencem. Nunca vai para a pasta geral nem para um drive. Nos backups do Mac entram os textos, que ficam no banco, e os arquivos dos fixados; os arquivos dos outros ficam fora, porque aqui vencem em dias.

## Prévia dos links

É a única coisa que esta função busca na rede. O site do link vê uma visita deste Mac, como a de um navegador sem conta: o endereço de rede e o da página. Ligada por padrão com o histórico, tem uma linha nos Ajustes. Desligar para na hora, esconde as prévias e não apaga nenhuma; ligar de novo mostra as que já existiam.

**Quando.** Só com o link na tela: depois de 0,7 s parado no painel, ou assim que é visto grande. Três sites por vez, cada link uma vez só. O que o site disse fica com o item (`link_preview`, e a imagem em `Clips/<id>/preview`) e some com ele; "não tem nada a mostrar" também fica, para ninguém perguntar de novo. Um site que não respondeu pode ser perguntado outra vez depois de 10 minutos. Fechar o painel para tudo. Com o histórico pausado ou desligado, ou se o app de origem ficou de fora, nada é pedido.

**Como.** `LinkFetcher`, com uma `URLSession` efêmera para cada prévia: sem cookies, cache, senhas, login nem a página de onde o link veio. O agente é `Mozilla/5.0 (compatible; LinkPreview)`, sem o nome do app nem do Mac, e o idioma pedido é o do app. Sempre `https`: um link `http` é pedido assim, e um site que só tem `http` fica sem prévia (o App Transport Security não deixaria). 5 s para a página, com até cinco redirecionamentos, cada um conferido como o primeiro, e 5 s para a imagem. Da página só se lê o começo, até o fim do `<head>` ou 1 MB. No modo de poucos dados nada é pedido. O `LinkPresentation` da Apple não é usado: a documentação não diz o que ele faz com scripts e cookies.

**O que nunca é aberto** (`LinkAddress`, `LinkSecrets`, `HostLookup`). Na dúvida, não é aberto, e o link aparece como foi copiado:

- Um número no lugar do nome, escrito de qualquer jeito; nome sem ponto, `.local` e os que só existem dentro de uma rede; porta que não seja 80 ou 443; usuário e senha no endereço.
- Um nome público que leva a um endereço que não é público, pelas listas da IANA, em IPv4 e IPv6. Todos os endereços do nome têm que ser públicos. Se o nome mudar entre a conferência e o pedido, o certificado segura: o pedido só é enviado a quem prova ter aquele nome.
- Um link que abre uma porta: código, token, assinatura, convite, confirmação, descadastro, nova senha, arquivo de quem tem o link, reunião. Vale o nome do parâmetro, o caminho, o formato do valor (o mesmo `SecretShape` que barra segredos) e o site (Google Drive, Notion, WhatsApp, Zoom, DocuSign e outros).

O que só diz onde a pessoa clicou (`utm_`, `fbclid` e parecidos) sai do endereço antes do pedido.

**O que é lido.** `og:`, `twitter:`, o `<title>` e a descrição, por um leitor próprio (`PageHead`, `PageFacts`) que não executa nada: conjunto de caracteres do cabeçalho ou da página, entidades, endereços relativos, HTML quebrado. O texto do site não é confiável: perde os caracteres de controle e os que invertem a direção, e tem tamanho máximo. Um site que responde a uma página interna com a sua porta de entrada ("Entrar", só o nome do site) conta como sem nada a mostrar. O título vira o do item quando o app não mandou um, e a busca o encontra.

**A imagem.** PNG, JPEG, GIF, WebP, HEIC ou AVIF, pelo conteúdo e não pelo que o site diz; nunca SVG. Até 6 MB e 64 milhões de pixels. É desenhada de novo com até 800 px antes de ser guardada, então nada do arquivo original fica além dos pixels.

**Na tela.** O item já nasce com lugar para a imagem quando ela existe ou ainda pode vir, então nada em volta se mexe quando ela chega; de um link sem imagem, ou que não pode ser aberto, ele nasce menor. Texto e imagem entram juntos, em uma troca suave. `LinkCover` olha a imagem e escolhe como mostrar: foto preenche; cartão com texto em fundo liso aparece inteiro, sobre a cor do próprio fundo; logotipo transparente fica com respiro, e o escuro vira claro sem mudar de cor; ícone pequeno não é esticado. Sem imagem, o título e a descrição ocupam o item. Visto grande, a imagem fica ao lado do texto; só ali há um sinal de espera, e só se o site demorar mais de 0,3 s. Nada avisa quando não há prévia: o link é o que sempre foi. A marca do serviço ao lado do endereço vem do app, nunca da rede.

## O que nunca é guardado

Quem decide é `ClipGuard`, puro e testado. A ordem é do mais barato ao mais caro, e o conteúdo só é lido depois que as duas primeiras passam.

1. **Marcado como secreto ou passageiro** por quem copiou: `org.nspasteboard.ConcealedType`, `TransientType`, `AutoGeneratedType` e as marcas antigas de cada app. O passageiro e o gerado saem sem aviso: é o que um expansor de texto escreve a cada uso.
2. **Vindo de um app de senhas** (1Password, Bitwarden, Senhas da Apple, Acesso às Chaves e outros), do cofre deles aberto em um navegador que diz a página, das extensões deles (as do Chrome e do Edge conferidas nas lojas, em `PasswordApps`), ou de um app que a pessoa excluiu. Também qualquer coisa copiada enquanto um campo de senha tem o teclado (`IsSecureEventInputEnabled`), menos em um terminal com a entrada segura sempre ligada.
3. **Com cara de segredo**: chave privada, token de serviço conhecido, número de cartão válido, frase de recuperação de carteira (12 palavras ou mais de uma das dez listas do BIP-39), link ou chave de verificação em duas etapas, códigos de reserva (com título, ou sozinhos, um por linha), código de verificação de seis dígitos com o nome dele ao lado, senha com rótulo (em português, inglês, espanhol, francês, alemão, italiano e holandês), em um arquivo de configuração ou dentro de um comando, senha do jeito que as pessoas mandam (com traço, sem sinal, "Login e senha: a / b", logo abaixo do e-mail, os quatro dígitos de um cartão), ou uma palavra só, comprida e misturada, que não é link, caminho, e-mail, cor nem identificador comum.

Uma senha só de letras ("senha: flamengo") só é reconhecida em uma mensagem curta, sozinha depois dos dois-pontos. O que não se distingue do comum entra: um número de seis dígitos sem nada em volta, uma palavra com ano sem rótulo ("Gato2024"), `password1` em minúsculas.

Com a entrada segura ligada por outro app, mesmo em segundo plano, nada é guardado. O macOS não diz oficialmente de quem ela é, então a linha diz só o que se sabe: "Há um campo de senha ativo em algum app".

Alguns apps de senhas não marcam o que copiam (o Senhas da Apple e o Proton Pass, por exemplo), e o macOS nem sempre diz de qual app veio. Eles costumam esvaziar a área de transferência pouco depois. Por isso, quando ela é esvaziada até 90 s depois de uma cópia que foi guardada, esse item sai do histórico. Para o que veio de um navegador são 10 minutos, porque janelas anônimas deixam a cópia vencer nesse prazo. É uma rede, não uma garantia, e os Ajustes dizem isso.

Quando algo é barrado, o conteúdo é descartado na hora e a tela mostra uma linha quieta: "Uma senha não foi guardada", com o motivo, uma vez só. Nada do conteúdo vai para a linha, o log ou o banco. A regra 3 pode ser desligada; as duas primeiras não. A mesma linha diz quando uma cópia não pôde ser gravada no disco.

O que o próprio Nocthly copia entra no histórico, menos o que veio dele. O que chega do iPhone pela área de transferência universal não entra: ler busca pelo ar, e uma senha de lá chega sem marca.

## Como percebe

O macOS não avisa quando algo é copiado. O app compara `changeCount`, um número, a cada 0,6 s com folga, só com a função ligada. Sem ninguém usando o Mac, passa a cada 3 s; com a tela apagada, bloqueada ou o Mac dormindo, para. É a única exceção à regra "parado é zero". O CI cobra o limite do app parado sem a função e mostra, sem cobrar, quanto ele gasta com ela ligada.

Se o macOS bloqueia a leitura (`accessBehavior`), a tela diz e leva ao ajuste certo. No 27.2 a Apple retirou a chave de teste dessa proteção (`EnablePasteboardPrivacyDeveloperPreview`), sinal de que ela passou a valer sempre. Em `.ask` o macOS pergunta **a cada leitura**, então o app lê uma vez, logo depois do clique que liga a função (é essa leitura que o põe na lista dos Ajustes do Sistema), e não lê mais nada até ver `.alwaysAllow`. A tela pede para permitir sempre.

O que é oficial e o que não é:

| O quê | Situação |
|---|---|
| `changeCount`, `types`, `accessBehavior` | Documentados pela Apple. Não há aviso de cópia nem API de histórico |
| `detectedPatterns`, `detectedValues`, `detectedMetadata` | Documentados, e não usados: reconhecem links, telefones, valores e o tipo de um arquivo, nada que diga "senha", e só do primeiro item. `types` já decide o que vale ler |
| `org.nspasteboard.*` | Convenção entre apps, não da Apple, que não tem um tipo para conteúdo secreto |
| `com.apple.is-remote-clipboard` | Não documentado. A Apple diz que não há API para a área de transferência universal. Se a marca sumir, o que vem do iPhone passa pelas outras regras |
| `IsSecureEventInputEnabled` | Documentado (TN2150). Vale para qualquer processo e não diz qual |
| Página dos Ajustes do Sistema (`Privacy_Pasteboard`) | Endereço não documentado. Se mudar, a pessoa acha o item em Privacidade e Segurança |

## Assistente

O assistente não enxerga o histórico e não tem ferramenta para ele. Com um link vão o endereço e o título, que pode ter vindo do site. Um item só vai para a IA quando a pessoa escolhe "Perguntar sobre isto", como conteúdo não confiável.
