import AppKit
import NocthlyCore
import NocthlyDemo
import UniformTypeIdentifiers

/// A day and a bit of somebody's copies, all of it invented.
enum ClipSamples {
    typealias Sample = (clip: Clip, payload: ClipPayload)

    private static let mail = Clip.Source(bundleID: "com.apple.mail", name: "Mail")
    private static let safari = Clip.Source(bundleID: "com.apple.Safari", name: "Safari")
    private static let finder = Clip.Source(bundleID: "com.apple.finder", name: "Finder")
    private static let xcode = Clip.Source(bundleID: "com.apple.dt.Xcode", name: "Xcode")
    private static let terminal = Clip.Source(bundleID: "com.apple.Terminal", name: "Terminal")
    private static let preview = Clip.Source(bundleID: "com.apple.Preview", name: "Preview")
    private static let notes = Clip.Source(bundleID: "com.apple.Notes", name: "Notes")
    private static let studio = Clip.Source(bundleID: "studio.sol.canvas", name: "Studio Sol")

    static func id(_ number: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-4000-9000-%012d", number)) ?? UUID() }

    // The ones that scenes point at.
    static let link = id(1), mailText = id(4), code = id(6), picture = id(3), color = id(2), files = id(10), chart = id(12), article = id(13)
    static let bread = id(8), museum = id(30), climb = id(31), radio = id(32), sun = id(33), story = id(34)

    static var all: [Sample] {
        [
            text(20, L("Rua das Laranjeiras, 210, sala 4", "210 Orange Street, suite 4"), mail, minutes: 2_900, isPinned: true),
            color(21, "#8B7CFF", studio, minutes: 5_000, isPinned: true),
            text(22, L("Marina Alves\nEstúdio Sol\n(11) 5555-0142", "Marina Alves\nStudio Sol\n(555) 555-0142"), notes, minutes: 9_000, isPinned: true),
            link(1, "https://linear.app/nocthly/issue/NOC-142/painel-de-copiados", L("NOC-142 Painel de copiados", "NOC-142 Clipboard panel"), safari, minutes: 1),
            color(2, "#F2C14E", studio, minutes: 6),
            image(3, .dusk, preview, minutes: 9),
            text(
                4, L(
                    "Oi, Marina! O vídeo fica pronto hoje à tarde. Assim que publicar eu te mando o link por aqui.",
                    "Hi Marina! The video will be ready this afternoon. I will send you the link here as soon as it is out."
                ), mail, minutes: 18, isFormatted: true
            ),
            text(5, L("Pedido 48-2913", "Order 48-2913"), safari, minutes: 26),
            text(6, """
                func closest(to x: CGFloat, in row: Row) -> UUID? {
                    row.tiles.min { abs($0.midX - x) < abs($1.midX - x) }?.id
                }
                """, xcode, minutes: 41),
            image(7, .poster, safari, minutes: 58),
            link(8, "https://exemplo.com.br/receitas/pao-de-fermentacao-natural", L("Pão de fermentação natural, do começo ao fim", "Sourdough bread, start to finish"), safari, minutes: 75),
            text(9, "swift test --package-path Packages/NocthlyKit", terminal, minutes: 90),
            files(10, ["roteiro.pdf", "capa.png", "trilha.wav", "legendas.srt"], finder, minutes: 128),
            text(11, L("Reunião às 15h", "Meeting at 3 PM"), notes, minutes: 150),
            image(12, .chart, preview, minutes: 1_500),
            text(13, essay, safari, minutes: 1_540, isFormatted: true),
            files(14, [L("Contrato final.pdf", "Final contract.pdf")], finder, minutes: 1_600),
            color(15, "#1E2148", studio, minutes: 1_610),
            link(16, "https://github.com/nocthly/nocthly/pull/84", L("Copiados: o histórico do que foi copiado", "Clipboard: a history of what was copied"), safari, minutes: 1_660),
            text(17, "{\"theme\": \"dark\", \"compact\": true, \"tabs\": [\"home\", \"clipboard\"]}", terminal, minutes: 1_700),
            link(18, "https://www.figma.com/design/k3/Painel", L("Painel, terceira versão", "Panel, third version"), safari, minutes: 4_400),
            text(19, L("Obrigado pela conversa de hoje!", "Thanks for the talk today!"), mail, minutes: 4_420),
        ]
    }

    /// Links whose sites have pictures of every kind, and one without any.
    static var links: [Sample] {
        [
            link(30, "https://museudaluz.example/agora/cidade-de-papel", L("Cidade de papel", "Paper city"), safari, minutes: 2),
            link(8, "https://exemplo.com.br/receitas/pao-de-fermentacao-natural", L("Pão de fermentação natural, do começo ao fim", "Sourdough bread, start to finish"), safari, minutes: 14),
            link(31, "https://doispicos.example/rotas", L("Rotas para o fim de semana", "Routes for the weekend"), safari, minutes: 22),
            link(34, "https://cadernoaberto.example/ensaios/o-que-fica-de-uma-conversa", L("O que fica de uma conversa", "What stays from a talk"), safari, minutes: 28),
            link(32, "https://radiomare.example/ao-vivo", L("Rádio Maré ao vivo", "Radio Maré live"), safari, minutes: 35),
            link(33, "https://solcalendario.example", "Sol", safari, minutes: 47),
            link(16, "https://github.com/nocthly/nocthly/pull/84", L("Copiados: o histórico do que foi copiado", "Clipboard: a history of what was copied"), safari, minutes: 58),
        ]
    }

    /// What the sites say, for the links that have one that answered.
    static var sites: [UUID: LinkPreview] {
        [
            bread: LinkPreview(
                title: L("Pão de fermentação natural, do começo ao fim", "Sourdough bread, start to finish"),
                summary: L(
                    "Farinha, água, sal e dois dias de paciência. Com as fotos de cada etapa e o que fazer quando a massa não cresce.",
                    "Flour, water, salt and two days of patience. With photos of every step, and what to do when the dough does not rise."
                ), imageURL: DemoPicture.loaf.file
            ),
            museum: LinkPreview(
                title: L("Cidade de papel", "Paper city"), summary: L("Até 30 de agosto, no Museu da Luz", "Until August 30, at the Museum of Light"), imageURL: DemoPicture.poster.file
            ),
            climb: LinkPreview(
                title: L("Rotas para o fim de semana", "Routes for the weekend"),
                summary: L("Doze trilhas perto da cidade, da mais leve à mais longa.", "Twelve trails near the city, from the easiest to the longest."), imageURL: DemoPicture.peaks.file
            ),
            radio: LinkPreview(title: L("Rádio Maré ao vivo", "Radio Maré live"), summary: L("Música o dia inteiro", "Music all day long"), imageURL: DemoPicture.wave.file),
            sun: LinkPreview(title: L("Sol, um calendário calmo", "Sol, a calm calendar"), summary: L("Para Mac e iPhone", "For Mac and iPhone"), imageURL: DemoPicture.sun.file),
            id(16): LinkPreview(
                title: L("Copiados: o histórico do que foi copiado, pull request 84", "Clipboard: a history of what was copied, pull request 84"), imageURL: DemoPicture.card.file
            ),
            story: LinkPreview(
                title: L("O que fica de uma conversa", "What stays from a talk"),
                summary: L(
                    "Um ensaio sobre as três frases que a gente leva de uma reunião de uma hora, e por que quase nunca são as que alguém anotou.",
                    "An essay on the three sentences we take from an hour of meeting, and why they are almost never the ones somebody wrote down."
                )
            ),
        ]
    }

    /// The files are invented too: all of them are there but the last one.
    static func look(at file: URL) -> FileLook {
        FileLook(icon: NSWorkspace.shared.icon(for: UTType(filenameExtension: file.pathExtension) ?? .data), isMissing: file.pathExtension == "srt")
    }

    static func some(_ ids: [UUID]) -> [Sample] { all.filter { ids.contains($0.clip.id) } }

    // MARK: Making them

    private static func make(
        _ number: Int, _ kind: Clip.Kind, _ text: String, title: String? = nil, _ source: Clip.Source, _ minutes: Double,
        isPinned: Bool = false, isFormatted: Bool = false
    ) -> Sample {
        let data = Data(text.utf8)
        return (
            Clip(
                id: id(number), kind: kind, text: text, title: title, source: source, copiedAt: DemoData.now.addingTimeInterval(-minutes * 60),
                isPinned: isPinned, hasFormatting: isFormatted, byteCount: data.count
            ),
            ClipPayload(items: [.init(representations: [.init(type: "public.utf8-plain-text", data: data)])])
        )
    }

    private static func text(_ number: Int, _ text: String, _ source: Clip.Source, minutes: Double, isPinned: Bool = false, isFormatted: Bool = false) -> Sample {
        make(number, .text, text, source, minutes, isPinned: isPinned, isFormatted: isFormatted)
    }

    private static func link(_ number: Int, _ address: String, _ title: String, _ source: Clip.Source, minutes: Double) -> Sample {
        make(number, .link, address, title: title, source, minutes)
    }

    private static func color(_ number: Int, _ hex: String, _ source: Clip.Source, minutes: Double, isPinned: Bool = false) -> Sample {
        make(number, .color, hex, source, minutes, isPinned: isPinned)
    }

    private static func files(_ number: Int, _ names: [String], _ source: Clip.Source, minutes: Double) -> Sample {
        make(number, .files, names.map { "/Users/ana/Desktop/\($0)" }.joined(separator: "\n"), source, minutes)
    }

    private static func image(_ number: Int, _ picture: DemoPicture, _ source: Clip.Source, minutes: Double) -> Sample {
        let png = picture.png ?? Data()
        var sample = make(number, .image, "", source, minutes)
        sample.clip.pixelWidth = picture.width
        sample.clip.pixelHeight = picture.height
        sample.clip.byteCount = png.count
        sample.payload = ClipPayload(items: [.init(representations: [.init(type: "public.png", data: png)])])
        return sample
    }

    private static var essay: String {
        L(
            """
            Um bom histórico de cópias desaparece quando você não precisa dele. Ele não pergunta nada, não avisa nada e não muda o jeito de copiar.

            Quando você volta para buscar algo, a memória costuma ser visual: era um gráfico, era azul, era aquele link longo. Por isso cada item aparece como ele é, e não como uma linha de texto com um rótulo do lado.

            A outra metade é o que fica de fora. Uma senha copiada tem que passar por aqui sem deixar rastro, e a pessoa precisa saber que foi assim.

            O resto é velocidade: abrir, digitar duas letras, apertar Return.
            """,
            """
            A good clipboard history disappears when you do not need it. It asks nothing, announces nothing and does not change how you copy.

            When you come back for something, memory tends to be visual: it was a chart, it was blue, it was that long link. That is why every item looks like what it is, and not like a line of text with a label beside it.

            The other half is what stays out. A password that is copied has to pass through here without a trace, and the person needs to know that it did.

            The rest is speed: open it, type two letters, press Return.
            """
        )
    }
}
