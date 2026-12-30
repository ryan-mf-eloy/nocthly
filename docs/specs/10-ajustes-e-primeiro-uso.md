# 10 · Ajustes e primeiro uso

## Ajustes

| Seção | Conteúdo |
|---|---|
| Geral | Idioma, abrir no login, tela, fechar ao clicar fora, atalhos |
| Aparência | Fundo, translucidez com prévia ao vivo, reduzir movimento |
| IA | Provedores com estado, chaves, modelo por finalidade, instruções |
| Reuniões | Nome e apelidos, idioma, motor, chamados, insights, tela, áudio |
| Notas | Tamanho da fonte, pasta espelho |
| Capturas | Ver spec 09 |
| Privacidade | Ocultação e autoteste, permissões, ferramentas sempre permitidas, apagar dados |
| Sobre | Versão, licenças, repositório, botão "Procurar atualização" |

Mudanças valem na hora. Chaves são mostradas só como "configurada", nunca em texto.

"Procurar atualização" consulta a página pública de versões do GitHub só quando a pessoa aperta o botão, e leva à página de download. O app não se atualiza sozinho: as janelas de um atualizador pronto (Sparkle) são do sistema e apareceriam em compartilhamentos.

## Primeiro uso

1. O rosto acorda: o que é o Nocthly.
2. Atalho: escolher e testar ali mesmo.
3. IA: detecta CLIs instalados e logados, ou recebe uma chave. Pode pular.
4. Nome e apelidos, para os chamados em reunião.
5. Permissões, uma a uma, com o motivo. Todas opcionais e pedidas de novo no momento do uso.
6. Ocultação: autoteste e resultado honesto.

## Apple

- Calendário e Lembretes por EventKit.
- App Intents para Atalhos e Spotlight: abrir o Nocthly, perguntar ao assistente, criar nota, capturar área.

## Idioma

`L("pt", "en")` no ponto de uso. A raiz da interface usa o idioma como identidade para redesenhar ao trocar. Datas e números usam `AppLanguage.current.locale`. Textos de permissão ficam em `InfoPlist.xcstrings`.
