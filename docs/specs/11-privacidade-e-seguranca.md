# 11 · Privacidade e segurança

## O que sai do Mac

| Dado | Para onde | Quando |
|---|---|---|
| Mensagens e contexto do assistente | Provedor escolhido | Ao enviar |
| Trechos da transcrição | Provedor escolhido | Insights, chamados e resumo, se ligados |
| Imagens | Provedor escolhido | Só se anexadas ou se a captura da reunião estiver ligada |
| Chamadas de ferramentas | Servidor MCP | Quando o agente usa a ferramenta |

Áudio nunca sai do Mac. Não há telemetria, contas nem servidor do Nocthly.

## Segredos

Keychain de início de sessão da pessoa, item genérico com serviço `app.nocthly`. Nunca em ajustes, logs, linha de comando ou erros. Chaves não vão para o ambiente dos CLIs.

As chaves ficam cifradas com a senha da conta, mas **não ficam presas a este Mac**: backups e o Assistente de Migração levam o arquivo do keychain junto. Prender ao Mac exige o keychain de proteção de dados, que o macOS só abre para apps com perfil de provisionamento da Apple, e o Nocthly é distribuído sem um.

## Superfícies

| Superfície | Risco | Defesa |
|---|---|---|
| Conteúdo de reunião, MCP e tela | Injeção de instruções | Marcação como não confiável e aprovação de ações |
| Socket do bridge | Outro processo local usa as ferramentas | Permissão 0600, token de uso único, que acaba com a resposta, verificação do usuário do par |
| Servidor MCP stdio | Executa código | Confirmação explícita do comando ao adicionar |
| Imagens em resultados de ferramentas | Quem escreveu o endereço descobre o IP e a leitura | Só carregam sozinhas dos domínios dos serviços do catálogo; as outras, com um clique |
| Views de MCP Apps | Exfiltração, navegação | CSP, sem persistência, links confirmados |
| Retorno do OAuth | Interceptação | PKCE, `state`, só 127.0.0.1, porta aleatória |
| Banco e capturas | Leitura por outros usuários | Pasta 0700 |
| Campo que recebe uma chave | A chave parar onde não deve | A área de transferência só é lida no clique em "Colar", o campo nunca mostra o valor, e uma chave recusada não fica guardada |
| Segunda cópia do executável | Um argumento do app fazer algo que não devia | `--check-system-audio` só cria um tap sem ler o som, responde pelo código de saída e termina antes de existir interface |

## Permissões do macOS

Microfone, áudio do sistema, gravação de tela, calendário e lembretes, cada uma pedida quando o recurso é usado. Nenhuma é obrigatória. O guia lê só a posição da janela dos Ajustes do Sistema, que é pública: não usa Acessibilidade, não clica por ninguém e some enquanto uma senha é pedida.

## Consentimento em reuniões

Confirmação por reunião, indicador visível para a pessoa, texto de aviso pronto e áudio descartado por padrão. As leis variam por país e **a adequação à LGPD ainda precisa de revisão jurídica**.

## Apagar

Ajustes > Privacidade apaga conversas, reuniões, notas ou tudo, com confirmação que diz quantos itens somem. Capturas salvas na pasta da pessoa não são apagadas.
