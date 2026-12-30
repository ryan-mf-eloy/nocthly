# 08 · Notas

## Editor

`NSTextView` com TextKit 2 e Markdown como texto salvo. A sintaxe fica esmaecida, não escondida.

- Ao vivo: títulos, negrito, itálico, riscado, código, blocos de código com cor, citação, listas, checklists clicáveis, links, imagens, divisória.
- Menu `/`: título 1 a 3, lista, lista numerada, checklist, citação, código, divisória, imagem, tabela, data, link para nota e ações de IA.
- Digitar: Enter continua a lista e sai dela se vazia; Tab e Shift-Tab mudam o nível; pares automáticos de `**`, `` ` ``, `[`; colar URL sobre seleção vira link; colar imagem anexa.
- Atalhos: ⌘B, ⌘I, ⌘E (código), ⌘K (link), ⌘⇧X (riscado), ⌘⇧L (checklist), ⌘F, ⌘Z.
- `[[Título]]` liga notas, com sugestão ao digitar.
- O estilo é recalculado só nos blocos alterados. Alvo: digitar em uma nota de 100 mil caracteres sem engasgo.

## IA na nota

Continuar, melhorar, resumir, corrigir, traduzir, extrair tarefas e pedido livre. O resultado aparece como prévia, e a pessoa aceita ou descarta. Nada muda sem aceitar.

## Lista

Fixadas primeiro, depois por edição. Busca em todo o texto com trecho destacado. Novo, fixar, apagar com desfazer por 6 s. Salva 400 ms após parar de digitar e ao fechar.

## Espelho em pasta

Opcional. Cada nota vira `<título>.md` com `nocthly_id` no cabeçalho YAML. Mudança externa mais nova que a nota atualiza o app; se os dois lados mudaram, o app guarda a versão externa como nota nova com "(conflito)". O app nunca apaga arquivo que não criou.
