import Foundation
import NocthlyCore

/// What a row says about its connection: one thing at most, and nothing when all is well.
nonisolated enum RowSign: Equatable {
    case ready
    /// It has just connected for the first time.
    case arrived
    case off
    case working(String)
    /// The sign-in has to be done again.
    case signIn
    /// It was stopped, or never got to start.
    case idle
    case offline
    case problem(Trouble)
}

/// How a connection is described to the person.
nonisolated enum ConnectionWords {
    static func sign(_ state: ConnectionState, hasArrived: Bool = false, isFresh: Bool = false) -> RowSign {
        switch state.status {
        case .connected: hasArrived ? .arrived : .ready
        case .disconnected: state.config.isEnabled ? .idle : .off
        case .connecting:
            .working(isFresh && state.config.auth.opensBrowser ? L("abrindo o navegador", "opening the browser") : L("conectando", "connecting"))
        case .authorizing: .working(L("continue no navegador", "continue in the browser"))
        case .failed(let message):
            switch Trouble(message) {
            case .signIn: .signIn
            case .offline: .offline
            case let trouble: .problem(trouble)
            }
        }
    }

    static func trouble(_ state: ConnectionState) -> Trouble? {
        if case .failed(let message) = state.status { Trouble(message) } else { nil }
    }

    /// It failed, and only the person can make it go on. No internet comes back by itself.
    static func needsPerson(_ state: ConnectionState) -> Bool { trouble(state).map { $0 != .offline } ?? false }

    /// What is wrong, in three words.
    static func problem(_ trouble: Trouble) -> String {
        switch trouble {
        case .signIn: L("precisa de login", "needs a sign-in")
        case .offline: L("sem internet", "offline")
        case .key: L("chave recusada", "key refused")
        case .asksForKey: L("pede uma chave", "asks for a key")
        case .needsClient: L("pede um app", "asks for an app")
        case .other(let words): words
        }
    }

    /// What to do about it.
    static func fix(_ trouble: Trouble, auth: ConnectionAuth) -> String {
        switch trouble {
        case .signIn: L("Entrar de novo", "Sign in again")
        case .key: change(auth)
        case .asksForKey: L("Usar uma chave", "Use a key")
        case .needsClient: L("Informar o app", "Enter the app")
        case .offline, .other: L("Tentar de novo", "Try again")
        }
    }

    static func accounts(_ count: Int) -> String {
        count == 1 ? L("1 conta", "1 account") : L("\(count) contas", "\(count) accounts")
    }

    /// Why an account may not take the app made with another one, while its page is open in the browser.
    static func otherApp(_ service: String) -> String {
        switch service {
        case "slack": L("Outro workspace pede outro app.", "Another workspace needs its own app.")
        case "github": L("Uma organização pode pedir o próprio app.", "An organization may want its own app.")
        default: L("Se a conta for recusada, crie um app com ela.", "If the account is refused, make an app with it.")
        }
    }

    /// The button that leads to another way of signing in.
    static func use(_ way: CatalogEntry) -> String {
        switch way.auth {
        case .none: L("Usar o app do \(way.name)", "Use the \(way.name) app")
        case .header: L("Usar um token", "Use a token")
        case .oauth, .oauthClient: signIn(to: way)
        }
    }

    static func signIn(to entry: CatalogEntry) -> String { L("Entrar com o \(entry.name)", "Sign in with \(entry.name)") }

    /// The whole state, for VoiceOver.
    static func status(_ state: ConnectionState) -> String {
        switch state.status {
        case .disconnected: state.config.isEnabled ? L("Desconectada", "Disconnected") : L("Desligada", "Off")
        case .connecting: L("Conectando", "Connecting")
        case .authorizing: L("Esperando seu login no navegador", "Waiting for your sign-in in the browser")
        case .connected(let count): L("Conectada", "Connected") + ", " + tools(count)
        case .failed(let message): message
        }
    }

    /// What was pasted, by name.
    static func name(_ pasted: Pasted) -> String {
        switch pasted {
        case .nothing, .unclear: ""
        case .service(let entry): entry.title
        case .address(let form): revealed(form.finalName)
        case .servers(let found):
            found.connections.count == 1
                ? revealed(found.connections[0].config.name)
                : L("\(found.connections.count) servidores", "\(found.connections.count) servers")
        }
    }

    static func tools(_ count: Int) -> String {
        count == 1 ? L("1 ferramenta", "1 tool") : L("\(count) ferramentas", "\(count) tools")
    }

    /// Under a logo there is room for one word.
    static func shortName(_ entry: CatalogEntry) -> String {
        switch entry.id {
        case "google-calendar": L("Agenda", "Calendar")
        case "google-drive": "Drive"
        default: entry.name
        }
    }

    /// Where a connection goes: a host, or a program.
    static func destination(_ transport: ConnectionTransport) -> String {
        switch transport {
        case .http(let url): revealed(url.host.map { $0 + (url.port.map { ":\($0)" } ?? "") } ?? url.absoluteString)
        case .stdio: revealed(transport.commandLine ?? "")
        }
    }

    /// Something about the address or the command worth knowing before saying yes.
    static func warning(_ transport: ConnectionTransport) -> String? {
        if transport.showsKey {
            if case .http = transport {
                return L("A chave está no endereço, à vista.", "The key is in the address, in plain sight.")
            }
            return L("A chave está no comando, à vista.", "The key is in the command, in plain sight.")
        }
        if case .http(let url) = transport, url.scheme?.lowercased() == "http", !PasteReader.isLocal(url.host?.lowercased() ?? "") {
            return L("Sem criptografia", "Not encrypted")
        }
        return nil
    }

    static func policy(_ policy: ToolPolicy) -> String {
        switch policy {
        case .allow: L("Livre", "Free")
        case .ask: L("Perguntar", "Ask")
        case .block: L("Nunca", "Never")
        }
    }

    static func group(_ access: ToolAccess) -> String {
        switch access {
        case .read: L("Ler", "Read")
        case .write: L("Alterar", "Change")
        case .destructive: L("Apagar", "Delete")
        }
    }

    static func symbol(_ access: ToolAccess) -> String {
        switch access {
        case .read: "eye"
        case .write: "pencil"
        case .destructive: "trash"
        }
    }

    /// What signing out means depends on how the connection signs in. `nil` when there is nothing to forget.
    static func signOut(_ auth: ConnectionAuth) -> String? {
        switch auth {
        case .none: nil
        case .oauth, .oauthClient: L("Sair da conta", "Sign out")
        case .header: L("Esquecer a chave", "Forget the key")
        }
    }

    /// Changing what the person gave to connect.
    static func change(_ auth: ConnectionAuth) -> String {
        if case .header = auth { L("Trocar a chave", "Change the key") } else { L("Trocar o app", "Change the app") }
    }

    /// Things to try, each a question the assistant can answer by only reading.
    static func examples(_ service: String?, name: String) -> [String] {
        switch service {
        case "notion": [
            L("Resuma o plano de lançamento no Notion", "Summarize the launch plan in Notion"),
            L("O que mudou no Notion esta semana?", "What changed in Notion this week?"),
        ]
        case "granola": [
            L("O que decidimos nas reuniões desta semana?", "What did we decide in this week's meetings?"),
            L("Quais tarefas ficaram comigo no Granola?", "Which tasks are mine in Granola?"),
        ]
        case "linear": [
            L("O que está comigo neste ciclo do Linear?", "What is mine in this Linear cycle?"),
            L("Quais tarefas do Linear estão atrasadas?", "Which Linear issues are late?"),
        ]
        case "higgsfield": [
            L("Quais modelos de imagem o Higgsfield tem?", "Which image models does Higgsfield have?"),
            L("Mostre o que gerei no Higgsfield", "Show what I made in Higgsfield"),
        ]
        case "atlassian": [
            L("O que está comigo no Jira?", "What is mine in Jira?"),
            L("Ache a página de onboarding no Confluence", "Find the onboarding page in Confluence"),
        ]
        case "todoist", "clickup": [
            L("O que vence hoje no \(name)?", "What is due today in \(name)?"),
            L("Quais tarefas do \(name) estão atrasadas?", "Which \(name) tasks are late?"),
        ]
        case "sentry": [
            L("Quais erros novos apareceram no Sentry hoje?", "Which new errors showed up in Sentry today?"),
            L("Qual erro do Sentry atinge mais gente?", "Which Sentry error affects the most people?"),
        ]
        case "intercom": [
            L("Quais conversas do Intercom esperam resposta?", "Which Intercom conversations are waiting for an answer?"),
            L("Do que mais reclamaram no Intercom esta semana?", "What did people complain about most in Intercom this week?"),
        ]
        case "stripe": [
            L("Quais pagamentos falharam no Stripe esta semana?", "Which payments failed in Stripe this week?"),
            L("Quem assinou pelo Stripe este mês?", "Who subscribed through Stripe this month?"),
        ]
        case "airtable": [
            L("Quais bases eu tenho no Airtable?", "Which bases do I have in Airtable?"),
            L("O que mudou no Airtable hoje?", "What changed in Airtable today?"),
        ]
        case "slack": [
            L("O que perdi no Slack hoje?", "What did I miss on Slack today?"),
            L("Alguém está esperando resposta minha no Slack?", "Is anyone waiting for me on Slack?"),
        ]
        case "gmail": [
            L("Quais e-mails precisam de resposta?", "Which emails need an answer?"),
            L("Resuma os e-mails de hoje", "Summarize today's email"),
        ]
        case "google-calendar": [
            L("Como está minha agenda amanhã?", "What does tomorrow look like?"),
            L("Quando tenho duas horas livres esta semana?", "When do I have two free hours this week?"),
        ]
        case "google-drive": [
            L("Quais arquivos do Drive mudaram hoje?", "Which Drive files changed today?"),
            L("Ache a última apresentação no Drive", "Find the latest slides in Drive"),
        ]
        case "github": [
            L("Quais pull requests esperam minha revisão?", "Which pull requests are waiting for my review?"),
            L("Resuma as issues abertas esta semana", "Summarize the issues opened this week"),
        ]
        case "gitlab": [
            L("Quais merge requests esperam minha revisão?", "Which merge requests are waiting for my review?"),
            L("Quais issues do GitLab estão abertas comigo?", "Which GitLab issues are open and mine?"),
        ]
        case "superhuman": [
            L("Quais e-mails precisam de resposta?", "Which emails need an answer?"),
            L("O que tenho na agenda amanhã?", "What is on my calendar tomorrow?"),
        ]
        case "posthog": [
            L("Quantos usuários ativos tive por dia esta semana?", "How many daily active users did I have this week?"),
            L("Quais erros atingem mais gente no PostHog?", "Which PostHog errors affect the most people?"),
        ]
        case "vidiq": [
            L("Quais canais eu tenho no vidIQ?", "Which channels do I have in vidIQ?"),
            L("Quantos créditos me restam no vidIQ?", "How many vidIQ credits do I have left?"),
        ]
        case "figma": [
            L("Quais comentários do Figma esperam resposta?", "Which Figma comments are waiting for an answer?"),
            L("Descreva este quadro do Figma: cole o link", "Describe this Figma frame: paste the link"),
        ]
        case "obsidian": [
            L("O que anotei no Obsidian esta semana?", "What did I write in Obsidian this week?"),
            L("Ache minhas notas sobre preços", "Find my notes about pricing"),
        ]
        default: [L("O que dá para fazer com \(name)?", "What can I do with \(name)?")]
        }
    }
}

extension ConnectionAuth {
    nonisolated var opensBrowser: Bool {
        switch self {
        case .oauth, .oauthClient: true
        case .none, .header: false
        }
    }
}

extension ConnectionStatus {
    nonisolated var isConnected: Bool { if case .connected = self { true } else { false } }
    nonisolated var isUnderWay: Bool { self == .connecting || self == .authorizing }
}
