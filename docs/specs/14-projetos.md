# 14 · Projetos

Um projeto separa um assunto do outro: as reuniões, as notas e as conversas dele, e o que o assistente pode ver quando se fala dele.

## Modelo

`Project`: nome, símbolo ou emoji, cor, contexto (texto livre: quem é o cliente, siglas, o que importa), conexões permitidas (todas, ou só algumas) e arquivado. Reunião, nota e conversa têm no máximo um projeto. Apagar um projeto não apaga reunião, nota nem conversa: ficam sem projeto. Os jargões, as memórias e o conhecimento que eram só dele somem junto, e a pergunta diz isso.

## O projeto em uso

Existe **um** projeto em uso, ou "Tudo", e ele vale para o app inteiro: Reuniões, Notas e o histórico do Assistente mostram só o que é dele, e o que nasce entra nele. A escolha fica guardada.

- O seletor é o nome com a cor do projeto, no cabeçalho de Início, Reuniões, Notas e da lista de conversas. Uma conversa mostra só o projeto dela, ao lado do campo de escrever. Sem nenhum projeto criado, ele não aparece: quem não usa não vê. Um "Novo projeto" fica no "…" dessas telas.
- Criar é digitar o nome e Return. O nome de um arquivado traz ele de volta. Cor e símbolo já vêm escolhidos.
- Mover um item é um pedido no menu dele ou no nome do projeto dentro dele. A nota que o Nocthly escreve de uma reunião vai junto com ela, a menos que a pessoa já a tenha posto em outro lugar. Desfazer traz de volta só o que foi junto.
- Eventos que as reuniões passadas põem em outro projeto somem da lista; os que ninguém sabe de quem são ficam. Capturas não têm projeto e só aparecem no Início com "Tudo".
- Com "Tudo", cada item de uma lista mostra a cor do seu projeto.

## A página do projeto

Abre pelo seletor. Em cima, nome, cor e símbolo editáveis no lugar. Abaixo, o que é dele, por data: reuniões, notas e conversas juntas, com filtro por tipo, e "Perguntar sobre este projeto". Ao lado, o contexto e as conexões. Arquivar e apagar no "…".

## Reuniões

Cada reunião entra em um projeto sem perguntar, nesta ordem:

1. o da última reunião da mesma série da agenda;
2. o da última com o mesmo título, sem contar datas e números;
3. o da maioria das reuniões com as mesmas pessoas (pelo menos duas, e todas concordam);
4. o projeto em uso.

O aviso diz o projeto. O consentimento e a reunião também, e trocá-lo ali vale na hora para as respostas sugeridas: a que está sendo escrita recomeça. A troca ensina: a próxima da série já vem certa. `ProjectGuess` é puro e testado.

## O assistente

O escopo é uma barreira, não um pedido ao modelo.

- Uma conversa tem o projeto em que nasceu. Com projeto, `notes_search`, `notes_read`, `meetings_search` e `meeting_current` só alcançam o que é dele; um id de fora responde como inexistente, sem dizer que existe. Ferramentas de conexões não permitidas nem são oferecidas. Nota criada pelo assistente entra no projeto. `calendar_events` só diz o horário dos eventos de outros projetos, como ocupado.
- Sem projeto, alcança tudo.
- O nome e o contexto do projeto entram nas instruções do sistema. O contexto é texto da pessoa; o resto continua não confiável.
- A resposta sugerida quando chamam a pessoa em uma reunião usa o projeto da reunião. Uma pergunta sobre a reunião também, e recomeça se ela mudar de projeto antes do fim.
- A checagem é no `ToolHub`, pelo `ToolScope`, e vale também para os programas de linha de comando.
- Mudar o projeto de uma conversa começa uma sessão nova no programa de linha de comando, para que ele não lembre do que leu antes. Se ela muda enquanto uma resposta é escrita, nada mais do projeto antigo é usado. As mensagens já trocadas continuam na conversa, e quem a move leva junto o que está escrito nelas.
- A conversa mostra o que o assistente alcança: a cor e o nome do projeto ao lado do campo de escrever.

## Arquivos

Na pasta geral, as reuniões de um projeto ficam em uma subpasta com o nome dele: `Reuniões/<Projeto>/<data e título>`. Mudar de projeto ou renomeá-lo move a pasta, com as regras de `Export`: nunca sobrescreve nem perde o que a pessoa mudou. As notas espelhadas continuam em uma pasta só, para não quebrar links de quem usa Obsidian.
