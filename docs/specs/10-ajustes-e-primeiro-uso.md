# 10 · Ajustes e primeiro uso

## Ajustes

Uma coluna de nomes à esquerda, sem ícones, e o conteúdo à direita, direto no painel. A busca do cabeçalho encontra qualquer ajuste pelo nome ou por outra palavra para a mesma coisa, em português e em inglês, com ou sem acento. Ela abre a seção, desdobra o que for preciso e acende a linha por um instante. As setas trocam de seção e Tab entra no conteúdo.

| Seção | Conteúdo |
|---|---|
| Geral | Atalho principal com teclas grandes, os outros numa linha que abre, idioma, abrir no login, tela, abrir pronto para digitar, fechar ao clicar fora |
| Aparência | Fundo por miniaturas, transparência com o painel mudando na hora, animações |
| Inteligência | Provedores juntos, com estado e uma ação; quem responde (modelo e esforço) no assistente e nas reuniões; o resto e as instruções em linhas que abrem |
| Onde guardar | Este Mac, iCloud Drive, Google Drive, Dropbox, OneDrive, Box ou outra pasta; o que vai para lá |
| Reuniões | Como te chamam, idioma, o que fazer quando te chamam, imagens automáticas, áudio |
| Capturas | Ver spec 09 |
| Notas | Tamanho da letra, pasta própria (um cofre do Obsidian, por exemplo) |
| Privacidade | Ocultação com o resultado do teste, o que fica e o que sai, permissões, o que roda sem perguntar, apagar dados. No rodapé: versão, licenças, apresentação e atualização |

- Mudanças valem na hora, sem botão de salvar.
- Cada linha tem nome e controle. Uma segunda linha só quando a pessoa não teria como saber a consequência.
- Um provedor aparece uma vez só, com o caminho que funciona: a assinatura pelo CLI, quando ele está instalado e conectado, ou a chave. Ver spec 05. Quando falta entrar na conta, "Entrar" copia o comando, abre o Terminal e o app percebe sozinho quando deu certo.
- Colar uma chave em qualquer campo de IA reconhece de quem ela é pelo formato, guarda no Keychain, testa e a linha ganha um visto. A chave nunca volta a aparecer. Remover a chave também esquece o modelo e o esforço escolhidos naquele serviço.
- O que pouca gente muda fica atrás de "Mais" ou de uma linha que abre. As licenças têm uma página própria, lida de `THIRD_PARTY_NOTICES.txt`.
- "Procurar atualização" consulta a página pública de versões do GitHub só quando a pessoa aperta o botão, e leva à página de download. O app não se atualiza sozinho: as janelas de um atualizador pronto (Sparkle) são do sistema e apareceriam em compartilhamentos.

## Onde guardar

Uma pasta geral para o app inteiro, com uma subpasta por assunto: Reuniões, Capturas, Notas. De fábrica é `~/Pictures/Nocthly`.

- Os drives aparecem como logos. Os instalados neste Mac estão prontos: um clique escolhe, e o app deles envia para a nuvem. O que não está instalado aparece apagado e leva à página dele. Não há conta para conectar nem chave para guardar.
- O banco de dados do Nocthly e uma cópia das imagens das reuniões ficam sempre neste Mac. Se o drive estiver fora do ar, nada se perde: o que falta vai quando ele voltar.
- Trocar de pasta oferece uma vez, em uma linha, levar o que já existe. Nada é apagado do lugar antigo sem a pessoa pedir.
- Capturas e Notas podem ter uma pasta só delas.
- O contrato é `StorageLocating` e `AppSettings.folder(for:)`, em `NocthlyCore`.

## Primeiro uso

Três passos de menos de um minuto. Cada um tem uma ação e tudo pode ser pulado.

1. **"Eu moro aqui em cima."** O rosto acorda e mostra o atalho em teclas grandes, que descem quando a pessoa aperta. Apertar o atalho leva ao próximo passo: ela aprende fazendo. Clicar numa tecla permite trocar o atalho.
2. **"Encontrei o Claude neste Mac."** O app já procurou os CLIs instalados e o modelo do aparelho. O que está pronto vem marcado e um botão usa o melhor. O que falta aceita uma chave colada ali mesmo.
3. **"O que mais posso fazer?"** Ouvir reuniões, ver a tela e saber da agenda. Cada um pede a permissão com o guia abaixo. "Começar" está sempre disponível.

Não pergunta o que dá para saber: o nome vem da conta do Mac e o idioma vem do sistema. A ocultação é testada quando houver permissão de tela.

## Permissões

O app pede na hora em que a pessoa usa o recurso, uma por vez, e espera sem travar o resto. O pedido tem cinco estados: parado, pedindo, esperando os Ajustes do Sistema, permitido e bloqueado.

| Recurso | Permissão | Como |
|---|---|---|
| Ouvir reuniões | Microfone e Áudio do Sistema | Dois avisos do macOS em sequência, mostrados como dois pontos: "Você" e "Os outros" |
| Capturas, reunião vista na tela, autoteste de ocultação | Gravação de Tela | Aviso do macOS e uma chave nos Ajustes do Sistema, com o guia |
| Agenda | Calendário | Aviso do macOS, pedido na agenda vazia |
| Lembretes | Lembretes | Aviso do macOS, ao salvar o primeiro |

**O guia.** Quando é preciso ir aos Ajustes do Sistema, um cartão preto se encosta na janela deles e acompanha se ela se mexer. Ele mostra uma réplica da linha do Nocthly com a chave ligando em laço e uma frase: "Ligue o Nocthly". Quando a permissão chega, a chave vira um visto, o cartão some e o painel volta de onde parou. Sem ação da pessoa por 2 segundos depois do aviso, o app abre a página certa.

- O estado da Gravação de Tela é lido pelo que o app consegue ver (nomes de janelas de outros apps), porque a resposta oficial fica velha até reabrir o app.
- Áudio do Sistema não tem consulta: iniciar a captura é o que mostra o aviso.
- Negado: a linha mostra "Bloqueado" e o botão "Abrir Ajustes", que chama o guia.

## Apple

- Calendário e Lembretes por EventKit.
- App Intents para Atalhos e Spotlight: abrir o Nocthly, perguntar ao assistente, criar nota, capturar área.

## Idioma

`L("pt", "en")` no ponto de uso. A raiz da interface usa o idioma como identidade para redesenhar ao trocar. Datas e números usam `AppLanguage.current.locale`. Textos de permissão ficam em `InfoPlist.xcstrings`.
