# Agendas do Google e do Outlook

[Português](#português) · [English](#english)

## Português

O Nocthly lê as agendas por dois caminhos, e os dois podem ficar ligados ao mesmo tempo. Uma reunião que aparece nos dois é mostrada uma vez.

| | Conta do Mac | Entrar direto |
|---|---|---|
| Como | Ajustes do Sistema > Contas de Internet | Conexões > Agendas > Google ou Outlook |
| Antes | Nada | Registrar o app, uma vez, como explica esta página |
| Responder a um convite | No app Calendário, que o Nocthly abre | No próprio Nocthly: vou, talvez, não vou |

**Se você só quer ver a sua agenda, use a conta do Mac e pare aqui.** O resto da página é para quem monta o app e quer os botões "Google" e "Outlook". Sem o registro eles não aparecem.

O registro diz ao Google e à Microsoft qual app está pedindo para entrar. Ele não dá acesso à agenda de ninguém: isso cada pessoa autoriza no navegador, e as chaves ficam no Keychain do Mac dela.

### Google, só para você (5 minutos)

O modo pessoal cria um cliente que funciona apenas com a conta que o criou. Não pede verificação, não mostra o aviso de app não verificado e o login não vence em 7 dias.

1. Abra a [página do modo pessoal](https://console.cloud.google.com/auth/overview/personal?apis=ws,wsmcp,tasksmcp&clientType=desktop&isAgent=true) com a conta da agenda. O link já escolhe **Desktop app** e liga as APIs.
2. Em **Select Project**, escolha **Create a new project**.
3. Em **Name**, escreva `Nocthly`.
4. Confira se **Use this client for an AI-powered agent** está marcado. Sem isso o servidor da agenda recusa o app.
5. Marque **I agree to the Google API Services: User Data Policy.** e clique em **Continue**.
6. Copie o **Client ID** e o **Client Secret**. O segredo só aparece essa vez.

Não há endereço de retorno para preencher: um app de computador usa `http://127.0.0.1` com uma porta qualquer, e o Google já aceita.

Outra conta do Google recebe o erro `client_user_mismatch`. Um projeto pessoal não pode virar público depois: para outras pessoas, crie outro.

### Google, para outras pessoas

1. Crie um projeto no [Google Cloud](https://console.cloud.google.com/projectcreate).
2. Ligue as duas APIs: [Google Calendar API](https://console.cloud.google.com/flows/enableapi?apiid=calendar-json.googleapis.com) e [Calendar MCP API](https://console.cloud.google.com/flows/enableapi?apiid=calendarmcp.googleapis.com).
3. Em **Google Auth Platform > [Branding](https://console.cloud.google.com/auth/branding)**, clique em **Get Started**. Preencha **App name** com `Nocthly` e **User support email**, e siga com **Next**.
4. Em **Audience**, escolha **External** (ou **Internal**, se for só para a sua empresa no Google Workspace). Depois o e-mail em **Contact Information**, o aceite, **Continue** e **Create**.
5. Em **[Data Access](https://console.cloud.google.com/auth/scopes) > Add or Remove Scopes > Manually add scopes**, cole as três linhas, e use **Add to Table**, **Update** e **Save**:

   ```
   https://www.googleapis.com/auth/calendar.events
   https://www.googleapis.com/auth/calendar.calendarlist.readonly
   https://www.googleapis.com/auth/calendar.freebusy
   ```

6. Em **[Clients](https://console.cloud.google.com/auth/clients/create) > Create Client**, escolha **Desktop app**, dê o nome `Nocthly`, marque **Use this client for an AI-powered agent** e clique em **Create**. Copie o **Client ID** e o **Client Secret**.
7. Em **[Audience](https://console.cloud.google.com/auth/audience) > Test users > Add users**, ponha quem vai testar.

Enquanto o app está em **Testing**, só entram esses usuários de teste, até 100, e cada login vence em 7 dias. **Publish app** tira os dois limites, mas quem entra vê o aviso de app não verificado, e só 100 pessoas passam por ele. Para acabar com o aviso é preciso a verificação do Google (**Verification Center**), que pede um site e uma política de privacidade em um domínio seu.

### Outlook e Microsoft 365

Vale para contas pessoais (outlook.com, hotmail.com) e de trabalho.

1. Entre no [centro de administração do Microsoft Entra](https://entra.microsoft.com). É preciso ter uma conta do Azure; a gratuita basta. Em uma conta de empresa, você precisa ao menos do papel **Application Developer**.
2. Vá em **Entra ID > App registrations > New registration**.
3. Em **Name**, escreva `Nocthly`.
4. Em **Supported account types**, escolha **Any Entra ID Tenant + Personal Microsoft accounts**. Com outra opção, parte das contas não entra.
5. Clique em **Register** e copie o **Application (client) ID** da página **Overview**. É só ele: não crie segredo.
6. Em **Manage > Authentication > Redirect URI configuration**, clique em **Add Redirect URI**, escolha **Mobile and desktop applications**, escreva em **Custom redirect URIs** o endereço abaixo e clique em **Configure**:

   ```
   http://localhost
   ```

   Sem porta e sem barra no fim. Não use os blocos **Web** nem **Single-page application**.
7. Em **API permissions > Add a permission > Microsoft Graph > Delegated permissions**, marque `offline_access`, `User.Read` e `Calendars.ReadWrite` e clique em **Add permissions**.

**Contas de trabalho.** Muitas empresas não deixam cada pessoa autorizar um app novo. O Nocthly então diz que falta a aprovação e oferece **Copiar link**. O administrador abre o link, aprova uma vez, e todos da empresa podem entrar. Depois de aprovar, o navegador tenta abrir `localhost` e mostra um erro: é normal, a aprovação já valeu. Se você é o administrador da empresa onde registrou o app, use **API permissions > Grant admin consent**.

### Onde colocar

**No seu Mac.** Crie `App/Registration.local.xcconfig`, que o git ignora, com o que você tem. O que faltar fica sem botão.

```
GOOGLE_CLIENT_ID = 1234567890-exemplo.apps.googleusercontent.com
GOOGLE_CLIENT_SECRET = GOCSPX-exemplo
MICROSOFT_CLIENT_ID = 00000000-0000-0000-0000-000000000000
```

O login do GitHub fica no mesmo arquivo: veja [GITHUB.md](GITHUB.md).

Depois `xcodegen generate` e compile. As mesmas três palavras também valem como variáveis de ambiente para `scripts/release.sh`.

**No GitHub**, para o app que as Actions montam: **Settings > Secrets and variables > Actions**. Em **Variables**, `GOOGLE_CLIENT_ID` e `MICROSOFT_CLIENT_ID`. Em **Secrets**, `GOOGLE_CLIENT_SECRET`.

O "segredo" do Google vai dentro do app, e quem abre o pacote consegue ler. O Google sabe disso e escreve que, em apps instalados, ele não é tratado como segredo. Sozinho ele não abre agenda nenhuma. Ainda assim, não o ponha no repositório.

### Quando algo não funciona

| O que aparece | O que é |
|---|---|
| Não há botão "Google" ou "Outlook" | O app foi montado sem o ID daquele serviço |
| `client_user_mismatch` no Google | O cliente é pessoal e a conta é outra |
| `access_denied` no Google | A conta não está em **Test users** |
| O Google pede para entrar toda semana | O app está em **Testing** |
| "Falta ligar esta API no seu projeto do Google Cloud" | Uma das duas APIs está desligada. A mensagem traz o link |
| "Esta cópia do Nocthly não está registrada direito na Microsoft" | O endereço `http://localhost`, o tipo de conta ou o ID estão diferentes do que está acima |
| O administrador precisa aprovar | Mande a ele o link de **Copiar link** |
| Conta do Mac: a agenda não chega | Em Contas de Internet, abra a conta e ligue **Calendários** |

## English

Nocthly reads calendars in two ways, and both can be on at the same time. A meeting that is in both is shown once.

| | Account of the Mac | Signing in directly |
|---|---|---|
| How | System Settings > Internet Accounts | Connections > Calendars > Google or Outlook |
| Before | Nothing | Register the app, once, as this page explains |
| Answering an invitation | In the Calendar app, which Nocthly opens | In Nocthly itself: going, maybe, not going |

**If you only want to see your calendar, use the account of the Mac and stop here.** The rest of this page is for whoever builds the app and wants the "Google" and "Outlook" buttons. Without the registration they are not there.

The registration tells Google and Microsoft which app is asking to sign in. It gives access to nobody's calendar: each person allows that in the browser, and the keys stay in the Keychain of their Mac.

### Google, only for you (5 minutes)

Personal mode makes a client that only works for the account that made it. It needs no verification, shows no unverified app warning, and the sign-in does not expire in 7 days.

1. Open the [personal mode page](https://console.cloud.google.com/auth/overview/personal?apis=ws,wsmcp,tasksmcp&clientType=desktop&isAgent=true) with the account of the calendar. The link picks **Desktop app** and turns the APIs on.
2. In **Select Project**, pick **Create a new project**.
3. In **Name**, write `Nocthly`.
4. Check that **Use this client for an AI-powered agent** is ticked. Without it the calendar server refuses the app.
5. Tick **I agree to the Google API Services: User Data Policy.** and click **Continue**.
6. Copy the **Client ID** and the **Client Secret**. The secret is only shown this once.

There is no redirect address to fill in: a desktop app uses `http://127.0.0.1` with any port, and Google already takes it.

Another Google account gets the error `client_user_mismatch`. A personal project cannot be made public later: for other people, make another one.

### Google, for other people

1. Create a project in [Google Cloud](https://console.cloud.google.com/projectcreate).
2. Turn both APIs on: [Google Calendar API](https://console.cloud.google.com/flows/enableapi?apiid=calendar-json.googleapis.com) and [Calendar MCP API](https://console.cloud.google.com/flows/enableapi?apiid=calendarmcp.googleapis.com).
3. In **Google Auth Platform > [Branding](https://console.cloud.google.com/auth/branding)**, click **Get Started**. Fill in **App name** with `Nocthly` and **User support email**, and go on with **Next**.
4. In **Audience**, pick **External** (or **Internal**, if it is only for your company on Google Workspace). Then the address in **Contact Information**, the agreement, **Continue** and **Create**.
5. In **[Data Access](https://console.cloud.google.com/auth/scopes) > Add or Remove Scopes > Manually add scopes**, paste the three lines, then **Add to Table**, **Update** and **Save**:

   ```
   https://www.googleapis.com/auth/calendar.events
   https://www.googleapis.com/auth/calendar.calendarlist.readonly
   https://www.googleapis.com/auth/calendar.freebusy
   ```

6. In **[Clients](https://console.cloud.google.com/auth/clients/create) > Create Client**, pick **Desktop app**, name it `Nocthly`, tick **Use this client for an AI-powered agent** and click **Create**. Copy the **Client ID** and the **Client Secret**.
7. In **[Audience](https://console.cloud.google.com/auth/audience) > Test users > Add users**, add whoever is going to try it.

While the app is in **Testing**, only those test users get in, up to 100, and each sign-in expires in 7 days. **Publish app** lifts both limits, but whoever signs in sees the unverified app warning, and only 100 people get past it. To be rid of the warning you need Google's verification (**Verification Center**), which asks for a website and a privacy policy on a domain of yours.

### Outlook and Microsoft 365

For personal accounts (outlook.com, hotmail.com) and work accounts.

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com). You need an Azure account; the free one is enough. In an account of a company you need at least the **Application Developer** role.
2. Go to **Entra ID > App registrations > New registration**.
3. In **Name**, write `Nocthly`.
4. In **Supported account types**, pick **Any Entra ID Tenant + Personal Microsoft accounts**. With another option some accounts cannot sign in.
5. Click **Register** and copy the **Application (client) ID** from the **Overview** page. That is all: do not create a secret.
6. In **Manage > Authentication > Redirect URI configuration**, click **Add Redirect URI**, pick **Mobile and desktop applications**, write the address below in **Custom redirect URIs** and click **Configure**:

   ```
   http://localhost
   ```

   No port and no slash at the end. Do not use the **Web** or **Single-page application** tiles.
7. In **API permissions > Add a permission > Microsoft Graph > Delegated permissions**, tick `offline_access`, `User.Read` and `Calendars.ReadWrite` and click **Add permissions**.

**Work accounts.** Many companies do not let each person allow a new app. Nocthly then says that approval is missing and offers **Copy link**. The administrator opens the link, approves once, and everybody in the company can sign in. After approving, the browser tries to open `localhost` and shows an error: that is normal, the approval already counts. If you are the administrator of the company where you registered the app, use **API permissions > Grant admin consent**.

### Where they go

**On your Mac.** Create `App/Registration.local.xcconfig`, which git ignores, with what you have. What is missing simply has no button.

```
GOOGLE_CLIENT_ID = 1234567890-example.apps.googleusercontent.com
GOOGLE_CLIENT_SECRET = GOCSPX-example
MICROSOFT_CLIENT_ID = 00000000-0000-0000-0000-000000000000
```

Signing in with GitHub goes in the same file: see [GITHUB.md](GITHUB.md#english).

Then `xcodegen generate` and build. The same three names also work as environment variables for `scripts/release.sh`.

**On GitHub**, for the app that Actions builds: **Settings > Secrets and variables > Actions**. In **Variables**, `GOOGLE_CLIENT_ID` and `MICROSOFT_CLIENT_ID`. In **Secrets**, `GOOGLE_CLIENT_SECRET`.

Google's "secret" travels inside the app, and whoever opens the package can read it. Google knows, and writes that in installed apps it is not treated as a secret. On its own it opens no calendar. Still, do not put it in the repository.

### When something does not work

| What you see | What it is |
|---|---|
| There is no "Google" or "Outlook" button | The app was built without the ID of that service |
| `client_user_mismatch` at Google | The client is personal and the account is another one |
| `access_denied` at Google | The account is not in **Test users** |
| Google asks to sign in every week | The app is in **Testing** |
| "This API is not turned on in your Google Cloud project" | One of the two APIs is off. The message has the link |
| "This copy of Nocthly is not registered with Microsoft the right way" | The address `http://localhost`, the account type or the ID are not as above |
| An administrator has to approve | Send them the link from **Copy link** |
| Account of the Mac: the calendar does not arrive | In Internet Accounts, open the account and turn **Calendars** on |

Sources: [Google Calendar MCP](https://developers.google.com/workspace/calendar/api/guides/configure-mcp-server), [Google Auth Platform](https://support.google.com/cloud/answer/15544987), [Google, installed apps](https://developers.google.com/identity/protocols/oauth2#installed), [registering in Entra](https://learn.microsoft.com/entra/identity-platform/quickstart-register-app), [redirect addresses](https://learn.microsoft.com/entra/identity-platform/how-to-add-redirect-uri), [administrator consent](https://learn.microsoft.com/entra/identity-platform/v2-admin-consent).
