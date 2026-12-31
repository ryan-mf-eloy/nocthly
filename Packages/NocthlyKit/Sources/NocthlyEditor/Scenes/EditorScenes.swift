import AppKit
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The editor in each of its states, for the snapshot tool.
public enum EditorScenes {
    public static func all() -> [SnapshotScene] {
        [
            scene("editor-rich", text: rich),
            scene("editor-line", text: rich, staging: .writing(after: L("anúncio", "the post"))),
            scene("editor-selection", text: rich, staging: .selected(L("no dia 14", "on the 14th"))),
            scene("editor-blocks", text: blocks),
            scene("editor-slash", text: slash, staging: .typed("/")),
            scene("editor-slash-filter", text: slashFilter, staging: .typed("/t")),
            scene("editor-suggestions", text: suggestions, staging: .typed(L("[[Re", "[[Pr"))),
            scene("editor-find", text: rich, staging: .finding(L("orçamento", "budget"), replacing: false)),
            scene("editor-replace", text: rich, staging: .finding(L("orçamento", "budget"), replacing: true)),
            scene("editor-find-nothing", text: rich, staging: .finding("xyz", replacing: false)),
            scene("editor-last-picture", text: rich + "\n\n![](Attachments/a.png)\n", staging: .scrolledToEnd),
            scene("editor-tick-first", text: rich, staging: .ticking(task, moment: 0.1)),
            scene("editor-tick-middle", text: rich, staging: .ticking(task, moment: 0.5)),
            scene("editor-tick-last", text: rich, staging: .ticking(task, moment: 1)),
            scene("editor-working", text: rich, staging: .marked(nil, .working)),
            scene("editor-changed", text: rich, staging: .marked(paragraph, .changed)),
            scene("editor-empty", text: ""),
        ]
    }

    private static func scene(_ name: String, text: String, staging: EditorStaging? = nil) -> SnapshotScene {
        SnapshotScene(name, size: NotchLayout.size(for: .notes(note: nil))) { StagedEditor(text: text, staging: staging).nocthlyEnvironment() }
    }

    // MARK: - Texts

    private static var task: String { L("Rever o orçamento", "Review the budget") }
    private static var paragraph: String {
        L("A versão nova sai no dia 14, e o anúncio fica pronto", "The new version ships on the 14th, and the post is ready")
    }

    private static var rich: String {
        L("""
        # Lançamento de outubro

        Reunião com **Marina** e *Caio* sobre o orçamento. A versão nova sai no dia 14, e o anúncio fica pronto ~~na sexta~~ na quinta.

        ## Próximos passos

        - [x] Fechar o texto da página
        - [ ] Rever o orçamento com o financeiro
        - [ ] Gravar o vídeo com `demo.sh`

        ## Decisões

        1. Uma página só, sem formulário
        2. Preço igual para todos
           - Desconto anual de 20%
        3. Suporte por e-mail na primeira semana

        > O orçamento é o mesmo de abril. Se passar disso, avisar antes.

        Mais em [[Plano de lançamento]] e na [planilha](https://example.com/planilha).
        """, """
        # October launch

        Met with **Marina** and *Caio* about the budget. The new version ships on the 14th, and the post is ready ~~on Friday~~ on Thursday.

        ## Next steps

        - [x] Finish the copy for the page
        - [ ] Review the budget with finance
        - [ ] Record the video with `demo.sh`

        ## Decisions

        1. A single page, with no form
        2. The same price for everyone
           - 20% off for a full year
        3. Support by email in the first week

        > The budget is the same as in April. If it grows, say so first.

        More in [[Launch plan]] and in the [spreadsheet](https://example.com/sheet).
        """)
    }

    private static var blocks: String {
        L("""
        ### Medir a página

        ```swift
        // Tempo até a primeira resposta
        let start = Date.now
        let (data, _) = try await session.data(from: url)
        print("\\(data.count) bytes")
        ```

        | Página | Antes | Depois |
        |:--|--:|--:|
        | Início | 1,8 s | 0,6 s |
        | Preços | 2,1 s | 0,9 s |

        ---

        ![](Attachments/grafico.png)
        """, """
        ### Measure the page

        ```swift
        // Time to the first answer
        let start = Date.now
        let (data, _) = try await session.data(from: url)
        print("\\(data.count) bytes")
        ```

        | Page | Before | After |
        |:--|--:|--:|
        | Home | 1.8 s | 0.6 s |
        | Pricing | 2.1 s | 0.9 s |

        ---

        ![](Attachments/chart.png)
        """)
    }

    private static var slash: String {
        L("# Ideias para o podcast\n\nTrês convidados confirmados.\n\n/", "# Podcast ideas\n\nThree guests confirmed.\n\n/")
    }

    private static var slashFilter: String { slash + "t" }

    private static var suggestions: String {
        L("# Semana 41\n\nO que ficou da conversa está em [[Re", "# Week 41\n\nWhat came out of the conversation is in [[Pr")
    }
}

private struct StagedEditor: View {
    @State var text: String
    let staging: EditorStaging?
    @State private var controller = EditorController()

    var body: some View {
        MarkdownEditor(
            text: $text, controller: controller, placeholder: L("Comece a escrever", "Start writing"), titlesFirstLine: true,
            hooks: hooks, staging: staging
        )
        .frame(maxWidth: 628)
        .padding(.top, NTheme.Space.xxxl + NTheme.Space.xs)
        .frame(maxWidth: .infinity)
    }

    private var hooks: EditorHooks {
        var hooks = EditorHooks()
        hooks.imageURL = { _ in SamplePicture.url }
        hooks.pickImage = { nil }
        hooks.ask = {}
        hooks.linkSuggestions = { _ in Self.notes }
        hooks.slashActions = [
            EditorSlashAction(id: "ask", title: L("Pedir à IA", "Ask AI"), symbol: "face.smiling"),
            EditorSlashAction(id: "summary", title: L("Resumir com IA", "Summarize with AI"), symbol: "text.alignleft"),
        ]
        return hooks
    }

    private static var notes: [EditorLinkSuggestion] {
        [
            EditorLinkSuggestion(id: UUID(), title: L("Reunião com a Marina", "Project review with Marina"), detail: L("ontem", "yesterday")),
            EditorLinkSuggestion(id: UUID(), title: L("Retrospectiva de setembro", "Product retro, September"), detail: L("30 set", "Sep 30")),
            EditorLinkSuggestion(id: UUID(), title: L("Receita do bolo de fubá", "Pricing ideas"), detail: L("12 ago", "Aug 12")),
        ]
    }
}

/// A small bar chart in a temporary file, since the editor only shows files.
private enum SamplePicture {
    static let url: URL? = {
        let size = CGSize(width: 640, height: 240)
        guard let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(NColorValue(white: 0.12).nsColor.cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        for (index, height) in [70.0, 96, 88, 130, 152, 184].enumerated() {
            let color = index == 5 ? NTheme.Palette.accent : NTheme.Palette.textTertiary
            context.setFillColor(color.nsColor.cgColor)
            context.fill(CGRect(x: 48 + Double(index) * 94, y: 28, width: 62, height: height))
        }
        let file = FileManager.default.temporaryDirectory.appending(path: "nocthly-editor-sample.png")
        guard let image = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
              (try? png.write(to: file)) != nil else { return nil }
        return file
    }()
}
