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

Keychain, item genérico com serviço `app.nocthly`, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`. Nunca em ajustes, logs, linha de comando ou erros. Chaves não vão para o ambiente dos CLIs.

## Superfícies

| Superfície | Risco | Defesa |
|---|---|---|
| Conteúdo de reunião, MCP e tela | Injeção de instruções | Marcação como não confiável e aprovação de ações |
| Socket do bridge | Outro processo local usa as ferramentas | Permissão 0600, token por sessão, verificação do usuário do par |
| Servidor MCP stdio | Executa código | Confirmação explícita do comando ao adicionar |
| Views de MCP Apps | Exfiltração, navegação | CSP, sem persistência, links confirmados |
| Retorno do OAuth | Interceptação | PKCE, `state`, só 127.0.0.1, porta aleatória |
| Banco e capturas | Leitura por outros usuários | Pasta 0700 |

## Consentimento em reuniões

Confirmação por reunião, indicador visível para a pessoa, texto de aviso pronto e áudio descartado por padrão. As leis variam por país e **a adequação à LGPD ainda precisa de revisão jurídica**.

## Apagar

Ajustes > Privacidade apaga conversas, reuniões, notas ou tudo, com confirmação que diz quantos itens somem. Capturas salvas na pasta da pessoa não são apagadas.
