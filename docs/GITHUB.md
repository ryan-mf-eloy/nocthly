# Entrar com o GitHub

[Português](#português) · [English](#english)

## Português

O Nocthly se liga ao GitHub de dois jeitos. Os dois ficam na mesma tela, **Conexões > Adicionar > GitHub**, e podem conviver.

| | Entrar com o GitHub | Token |
|---|---|---|
| Como | Pelo navegador | Um token colado uma vez |
| Alcance | Todos os repositórios que você acessa | Só os que você escolher |
| Antes | Criar um app no GitHub, uma vez. Nada, se quem montou o Nocthly já criou | Nada |
| Vence | O GitHub renova sozinho | Na data que você escolher |

**Se você quer dar acesso a poucos repositórios, use o token:** o login do GitHub não separa por repositório.

### Criar o app (2 minutos)

O GitHub não aceita apps que ele não conhece, então o app precisa existir na sua conta ou na da sua empresa.

1. Abra [**New OAuth app**](https://github.com/settings/applications/new).
2. Em **Application name**, `Nocthly`.
3. Em **Homepage URL**, `https://github.com`. Qualquer endereço serve.
4. Em **Authorization callback URL**, exatamente `http://127.0.0.1/callback`, sem porta. O GitHub aceita qualquer porta nesse endereço, mas o caminho tem de ser este.
5. Clique em **Register application**, copie o **Client ID**, clique em **Generate a new client secret** e copie o segredo. Ele só aparece essa vez.
6. Cole os dois no Nocthly.

O mesmo app serve para todas as suas contas. Uma organização pode bloquear apps de fora: nesse caso um dono precisa aprovar, em **Settings > Third-party Access**.

### Um clique para quem usa o seu build

Coloque o app dentro do Nocthly que você monta. Em `App/Registration.local.xcconfig`, que o git ignora:

```
GH_CLIENT_ID = Ov23liExemplo000000
GH_CLIENT_SECRET = 0123456789abcdef0123456789abcdef01234567
```

Depois `xcodegen generate` e compile. As mesmas palavras valem como variáveis de ambiente para `scripts/release.sh`. Nas Actions: `GH_CLIENT_ID` em **Variables** e `GH_CLIENT_SECRET` em **Secrets**. É preciso ter os dois: faltando um, o Nocthly mostra o guia acima.

O segredo vai dentro do app, e quem abre o pacote consegue ler. Ele não abre conta nenhuma sozinho, mas permite que outro programa se apresente com o nome do seu app. Não o ponha no repositório.

### Quando algo não funciona

| O que aparece | O que é |
|---|---|
| "The redirect_uri is not associated with this application" | O callback não é `http://127.0.0.1/callback` |
| O serviço recusou o app | O ID ou o segredo está errado, ou o segredo foi apagado no GitHub |
| Repositórios da empresa não aparecem | A organização ainda não aprovou o app |

## English

Nocthly connects to GitHub in two ways. Both are on the same screen, **Connections > Add > GitHub**, and can live side by side.

| | Sign in with GitHub | Token |
|---|---|---|
| How | In the browser | A token pasted once |
| Reach | Every repository you can open | Only the ones you choose |
| Before | Create an app at GitHub, once. Nothing, if whoever built Nocthly already did | Nothing |
| Expires | GitHub renews it by itself | On the date you choose |

**To give access to only a few repositories, use the token:** signing in with GitHub does not tell repositories apart.

### Create the app (2 minutes)

GitHub does not take apps it does not know, so the app has to exist in your account or in your company's.

1. Open [**New OAuth app**](https://github.com/settings/applications/new).
2. In **Application name**, `Nocthly`.
3. In **Homepage URL**, `https://github.com`. Any address will do.
4. In **Authorization callback URL**, exactly `http://127.0.0.1/callback`, with no port. GitHub takes any port at that address, but the path has to be this one.
5. Click **Register application**, copy the **Client ID**, click **Generate a new client secret** and copy the secret. It is shown only that once.
6. Paste both in Nocthly.

The same app serves all of your accounts. An organization can block outside apps: an owner then has to approve it, in **Settings > Third-party Access**.

### One click for whoever uses your build

Put the app inside the Nocthly you build. In `App/Registration.local.xcconfig`, which git ignores:

```
GH_CLIENT_ID = Ov23liExample000000
GH_CLIENT_SECRET = 0123456789abcdef0123456789abcdef01234567
```

Then `xcodegen generate` and build. The same words work as environment variables for `scripts/release.sh`. In Actions: `GH_CLIENT_ID` in **Variables** and `GH_CLIENT_SECRET` in **Secrets**. Both are needed: without one of them, Nocthly shows the guide above.

The secret goes inside the app, and whoever opens the package can read it. By itself it opens nobody's account, but it lets another program introduce itself with the name of your app. Keep it out of the repository.

### When something does not work

| What you see | What it is |
|---|---|
| "The redirect_uri is not associated with this application" | The callback is not `http://127.0.0.1/callback` |
| The service refused the app | The ID or the secret is wrong, or the secret was deleted at GitHub |
| The company's repositories are missing | The organization has not approved the app yet |

Sources: [creating an OAuth app](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/creating-an-oauth-app), [authorizing OAuth apps](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps), [GitHub MCP server](https://github.com/github/github-mcp-server/blob/main/docs/host-integration.md).
