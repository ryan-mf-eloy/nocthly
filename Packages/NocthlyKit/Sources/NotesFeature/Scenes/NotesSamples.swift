import Foundation
import NocthlyCore
import NocthlyDemo

/// A fuller set of notes than the demo's, and services that fail or stop on purpose. All names are invented.
enum NotesSamples {
    static let meetingNoteID = UUID(uuidString: "00000000-0000-4000-8000-000000000301") ?? UUID()
    static let draftID = UUID(uuidString: "00000000-0000-4000-8000-000000000302") ?? UUID()
    static let tableID = UUID(uuidString: "00000000-0000-4000-8000-000000000303") ?? UUID()
    static var draftTitle: String { L("E-mail para os testadores", "Email to the testers") }

    static var notes: [Note] {
        // The demo's meeting note gives way to a longer one about the same subject.
        DemoData.notes.filter { $0.id != UUID(uuidString: "00000000-0000-4000-8000-000000000007") } + [
            note(meetingNoteID, meetingBody, age: 5_200, meeting: DemoData.pastMeeting.id, in: DemoData.launchProjectID),
            note(draftID, draftBody, age: 8_900, in: DemoData.launchProjectID, event: DemoData.events.first),
            note(tableID, tableBody, age: 96_000),
            note(nil, L(
                "# Ideias para o blog\nPor que escolhemos o notch e não a barra de menus.",
                "# Blog ideas\nWhy we chose the notch over the menu bar."
            ), age: 130_000),
            note(nil, L(
                "# Livros para ler\n- [ ] O design do dia a dia\n- [ ] Pense de novo",
                "# Books to read\n- [ ] The design of everyday things\n- [ ] Think again"
            ), age: 260_000),
            note(nil, L(
                "# Perguntas para a Priya\nComo medimos retenção na primeira semana do beta?",
                "# Questions for Priya\nHow do we measure retention in the first week of the beta?"
            ), age: 420_000, in: DemoData.clientProjectID),
            note(nil, L(
                "# Convites do beta\nVinte pessoas, metade delas designers.",
                "# Beta invites\nTwenty people, half of them designers."
            ), age: 610_000),
            note(nil, L(
                "# Viagem de março\nVoo de ida na quinta, volta no domingo à noite.",
                "# March trip\nFlight out on Thursday, back on Sunday night."
            ), age: 900_000),
            note(nil, L(
                "# Roteiro do vídeo\nAbrir com o notch parado por dois segundos.",
                "# Video script\nOpen on the idle notch for two seconds."
            ), age: 1_700_000, in: DemoData.launchProjectID),
        ]
    }

    private static func note(_ id: UUID?, _ body: String, age: TimeInterval, meeting: UUID? = nil, in project: UUID? = nil, event: CalendarEvent? = nil) -> Note {
        let date = DemoData.now.addingTimeInterval(-age)
        return Note(
            id: id ?? UUID(), body: body, createdAt: date.addingTimeInterval(-3_600), updatedAt: date, meetingID: meeting, projectID: project,
            event: event.map(LinkedEvent.init)
        )
    }

    private static var meetingBody: String {
        L(
            """
            # Planejamento do trimestre

            Reunião com a Marina e a Priya. O beta passa para **22 de janeiro**, para dar tempo de fechar os testes.

            ## O que decidimos
            - A integração com o Notion entra na primeira versão
            - O modo escuro é o único até março

            ## Próximos passos
            - [ ] Marina revisa a página de preços até terça
            - [ ] Enviar o plano de testes hoje, com o [[E-mail para os testadores]]

            > "Prefiro lançar menos e lançar bem." (Priya)
            """,
            """
            # Quarter planning

            Meeting with Marina and Priya. The beta moves to **January 22**, to leave time to finish testing.

            ## What we decided
            - The Notion integration ships in the first version
            - Dark mode is the only one until March

            ## Next steps
            - [ ] Marina reviews the pricing page by Tuesday
            - [ ] Send the test plan today, with the [[Email to the testers]]

            > "I would rather ship less and ship it well." (Priya)
            """
        )
    }

    private static var draftBody: String {
        L(
            """
            # E-mail para os testadores

            Oi pessoal, queria avisar vocês que a gente vai acabar tendo que adiar um pouco o beta, porque ainda tem umas \
            coisas de teste que a gente não conseguiu fechar, mas a ideia é que dia 22 já esteja com vocês.
            """,
            """
            # Email to the testers

            Hi everyone, I just wanted to let you know that we are going to end up having to push the beta a little, because \
            there are still some testing things that we did not manage to finish, but the idea is that you will have it on the 22nd.
            """
        )
    }

    private static var tableBody: String {
        L(
            """
            # Fornecedores de vídeo

            Três orçamentos para o vídeo do lançamento. O prazo pesa mais que o preço.

            | Estúdio | Prazo | Preço | Já trabalhamos |
            |:--|:--|--:|:--|
            | Alto Mar | 12 dias | R$ 8.400 | Duas vezes |
            | Casa Verde | 20 dias | R$ 6.900 | Não |
            | Janela | 15 dias | R$ 7.800 | Uma vez |

            - [x] Pedir os três orçamentos
            - [ ] Responder até sexta
            """,
            """
            # Video suppliers

            Three quotes for the launch video. Timing matters more than price.

            | Studio | Ready in | Price | Worked together |
            |:--|:--|--:|:--|
            | High Tide | 12 days | $1,680 | Twice |
            | Green House | 20 days | $1,380 | No |
            | Window | 15 days | $1,560 | Once |

            - [x] Ask for the three quotes
            - [ ] Answer by Friday
            """
        )
    }

    static var improved: String {
        L(
            """
            # E-mail para os testadores

            Oi, pessoal. Vamos adiar o beta em alguns dias para concluir os testes. Ele chega para vocês no dia **22 de janeiro**.
            """,
            """
            # Email to the testers

            Hi everyone. We are pushing the beta by a few days to finish testing. You will have it on **January 22**.
            """
        )
    }

    static var summary: String {
        L(
            """
            ## Resumo

            - O beta passa para **22 de janeiro**, para concluir os testes
            - A integração com o Notion entra na primeira versão
            - Até março, só existe o modo escuro
            - Marina revisa a página de preços até terça
            """,
            """
            ## Summary

            - The beta moves to **January 22**, to finish testing
            - The Notion integration ships in the first version
            - Dark mode is the only one until March
            - Marina reviews the pricing page by Tuesday
            """
        )
    }

    /// Answers with a fixed text, a part of it, or an error.
    struct Writer: TextGenerating {
        private let text: String
        private let stopsAt: Int?
        private let failure: AgentError?

        /// - Parameter stopsAt: writes this many characters and never finishes.
        init(_ text: String, stopsAt: Int? = nil, failure: AgentError? = nil) {
            self.text = text
            self.stopsAt = stopsAt
            self.failure = failure
        }

        func generate(system: String, prompt: String, images: [ImageAttachment], purpose: ModelPurpose) async throws -> String {
            if let failure { throw failure }
            return text
        }

        func streamText(
            system: String, prompt: String, images: [ImageAttachment], purpose: ModelPurpose
        ) -> AsyncThrowingStream<String, any Error> {
            AsyncThrowingStream { continuation in
                if let failure { return continuation.finish(throwing: failure) }
                continuation.yield(String(text.prefix(stopsAt ?? text.count)))
                if stopsAt == nil { continuation.finish() }
            }
        }
    }

    /// A repository in one of the states that are hard to reach.
    struct Repository: NotesRepository {
        enum Behaviour { case normal, empty, neverAnswers, unreadable, readOnly }

        private struct Failure: LocalizedError {
            var isReading: Bool
            var errorDescription: String? {
                isReading
                    ? L("O arquivo de dados está em uso por outro programa.", "The data file is in use by another program.")
                    : L("O disco está cheio.", "The disk is full.")
            }
        }

        private let behaviour: Behaviour
        init(_ behaviour: Behaviour) { self.behaviour = behaviour }

        func notes(in projectID: UUID?) async throws -> [Note] {
            switch behaviour {
            case .empty: return []
            case .neverAnswers: try await Task.sleep(for: .seconds(3_600)); return []
            case .unreadable: throw Failure(isReading: true)
            case .normal, .readOnly: return await NotesSamples.notes
            }
        }

        func note(id: UUID) async throws -> Note? { try await notes().first { $0.id == id } }
        func save(_ note: Note) async throws { if behaviour == .readOnly { throw Failure(isReading: false) } }
        func delete(id: UUID) async throws {}
        /// Without fragments, which the screen then takes from the notes. The ones of the demo repeat the title.
        func search(_ query: String, in projectID: UUID?, limit: Int) async throws -> [NoteSearchHit] {
            try await notes().filter { $0.body.localizedCaseInsensitiveContains(query) }.sorted { $0.updatedAt > $1.updatedAt }
                .prefix(limit).map { NoteSearchHit(note: $0, snippet: "") }
        }
        func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
    }
}
