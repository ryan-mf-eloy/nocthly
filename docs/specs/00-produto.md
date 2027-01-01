# 00 · Produto

O Nocthly é um copiloto de IA para macOS que vive no notch. Fechado, é indistinguível do hardware. Aberto por atalho, reúne assistente, reuniões assistidas, notas, capturas e as ferramentas que a pessoa já usa.

## Princípios

1. **Disfarce primeiro.** Parado, nada denuncia o app: sem ícone no Dock, na barra de menus ou notificações do sistema.
2. **Rápido.** O atalho responde em menos de 100 ms. Parado, o app não gasta CPU.
3. **Privado.** Sem servidor do Nocthly e sem telemetria. A transcrição roda no Mac, salvo se a pessoa escolher um serviço com a própria chave. Só vai para um provedor de IA o que a tarefa exige.
4. **Honesto.** O app diz o que não consegue garantir (ocultação) e pede confirmação antes de agir em nome da pessoa.
5. **Seu modelo, suas ferramentas.** Claude, GPT, Gemini ou o modelo local da Apple; por chave de API ou pela assinatura, através do CLI oficial.

## Requisitos

| ID | Requisito | Spec |
|---|---|---|
| R01 | Vive no notch, disfarçado; pílula equivalente em telas sem notch | 02 |
| R02 | Abre só quando a pessoa pede: por atalho personalizável ou puxando o notch | 02, 10 |
| R03 | Fluido e animado; leve quando parado | 03, 12 |
| R04 | Fundo preto sólido ou gradiente semitransparente, configurável | 03 |
| R05 | Logo: fundo preto, rosto centralizado | 03 |
| R06 | Oculto em compartilhamento de tela, com verificação honesta | 04 |
| R07 | Assistente com Claude, GPT e Gemini por API e por assinatura/CLI | 05 |
| R08 | Ferramentas com aprovação para ações que alteram algo | 05 |
| R09 | Integrações MCP: Notion, Granola, Linear, Higgsfield, Atlassian, Todoist, ClickUp, Airtable, GitLab, Sentry, PostHog, Intercom, Stripe, Superhuman, vidIQ, Slack, Google, GitHub, Obsidian, Figma e customizadas | 06 |
| R10 | Widgets da conexão em uso, integrados ao painel | 06 |
| R11 | Reuniões: detecta, escuta, transcreve | 07 |
| R12 | Reuniões: percebe quando a pessoa é chamada e sugere resposta com dados das conexões | 07 |
| R13 | Reuniões: insights ao vivo, resumo, decisões e tarefas | 07 |
| R14 | Reuniões: captura a tela compartilhada, da própria pessoa ou de terceiros | 07, 09 |
| R15 | Notas com editor avançado | 08 |
| R16 | Screenshots editáveis e configuráveis | 09 |
| R17 | Gravação de tela configurável | 09 |
| R18 | Preferências e primeiro uso dentro do notch | 10 |
| R19 | Calendário, Lembretes e Atalhos da Apple | 07, 10 |
| R20 | Interface em pt-BR e inglês | 10 |
| R21 | Abrir e usar o painel não tira o teclado nem o foco do app da pessoa | 02 |
| R22 | Navegação por gestos no trackpad | 02 |
| R23 | Pasta geral de armazenamento, no Mac ou em um drive | 10 |
| R24 | Interface limpa, com pouco texto, sem caixas dentro de caixas | 03 |
| R25 | Histórico do que é copiado, em qualquer formato, sem guardar senhas | 13 |
| R26 | Projetos que separam reuniões, notas, conversas e o contexto do assistente | 14 |
| R27 | O que está tocando, com player, prévia e atalho | 15 |
| R28 | Dois dedos para baixo sobre o notch, na barra de menus, abrem o painel | 02 |
| R29 | Arquivos e mídias anexados à conversa com o assistente | 05 |
| R30 | Falar em vez de digitar; o texto aparece no campo e a pessoa envia | 05 |
| R31 | Agendas do Google e do Outlook, pelo Mac ou por login direto, com resposta a convites | 06, 07 |
| R32 | Mais de uma conta por conexão, sem uma tomar o lugar da outra | 06 |
| R33 | Ações nos cartões das conexões, com confirmação: revisar um pull request, mudar o status de uma tarefa | 06 |
| R34 | O que o assistente sabe da pessoa: preferências, conhecimento, jargões e memória | 05, 10 |
| R35 | Um aviso discreto no notch, minutos antes de cada reunião da agenda | 07, 10 |
| R36 | GitLab, Superhuman, PostHog e vidIQ; GitHub por login ou por token | 06 |
| R37 | Criar eventos na agenda pedida; quando um serviço recusa, o motivo dele chega a quem pediu | 05, 06 |
| R38 | O idioma se escolhe na reunião e fica o último; reunião e nota ligadas ao evento da agenda, sozinhas ou pela pessoa | 07, 08 |
| R39 | Obsidian com mais de um cofre | 06 |
| R40 | Figma | 06 |
| R41 | Skills para o assistente, no formato aberto | 05, 10 |
| R42 | Citar notas, reuniões, eventos, conexões e skills com "@" | 05 |
| R43 | Agenda em dia, semana e mês, com as agendas compartilhadas | 06, 07 |

## Início

Uma linha para escrever e uma coisa em foco. A linha pergunta à IA, encontra notas, reuniões e conversas e cria nota com o mesmo texto. O foco é o que mais importa agora, nesta ordem: aprovação pendente, reunião, gravação, resposta em andamento, próximo evento, agenda do dia. Ao lado, os recentes. Nota, captura e gravação novas ficam no cabeçalho.

## Fora desta versão

- Comandos de voz e controle do Mac (estilo Skydive). A camada de agentes já trata a entrada como texto vindo de qualquer origem, então a voz entra sem mudar o resto.
- Gerenciador de senhas e snippets: aparecem nas imagens de referência, mas só como referência visual.
- Windows, iOS e Macs com macOS anterior ao 26.
