import NocthlyCore
import SwiftUI

/// Every component in every state, for the snapshot tool.
public enum DesignScenes {
    public static func all() -> [SnapshotScene] {
        foundations + controls + screens + panels + content + WidgetScenes.all()
    }

    // MARK: - Foundations

    private static var foundations: [SnapshotScene] {
        [
            scene("design-theme", 720, 400) { ThemeGallery() },
            scene("design-face", 640, 250) {
                HStack(spacing: NTheme.Space.xxl) {
                    ForEach(NocthlyFace.Mood.allCases, id: \.self) { mood in
                        VStack(spacing: NTheme.Space.m) {
                            NocthlyFace(mood: mood, isActive: false).frame(height: 56)
                            caption(mood.rawValue)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                NocthlyFace(isActive: false).frame(height: 18)
            },
            SnapshotScene("design-notch-background", size: CGSize(width: 660, height: 260)) {
                HStack(spacing: NTheme.Space.xl) {
                    background("solid", .solid, 0.5)
                    background("gradient 0%", .gradient, 0)
                    background("gradient 100%", .gradient, 1)
                }
                .padding(NTheme.Space.l)
                .nocthlyEnvironment()
            },
            scene("design-services", 720, 420) {
                let known = BrandArt.sources.keys.sorted()
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: NTheme.Space.l), count: 12), spacing: NTheme.Space.xl) {
                    ForEach(known, id: \.self) { ServiceIcon(id: $0, name: $0, size: 28) }
                }
                HStack(spacing: NTheme.Space.xl) {
                    ForEach(["notes", "meetings", "calendar", "captures", "reminders"], id: \.self) { ServiceIcon(id: $0, name: $0) }
                    ForEach(["Acme", "Estúdio Sol", "Zeta"], id: \.self) { ServiceIcon(id: nil, name: $0) }
                    NAvatarStack(["Marina Alves", "Theo Brandt", "Priya Nair", "Sam Lee", "Ana", "Rui"])
                    NAvatar(name: "Marina Alves", side: 32, isMe: true)
                }
                HStack(spacing: NTheme.Space.xl) {
                    Waveform(levels: (0..<48).map { Float(abs(sin(Double($0) * 0.55)) * (0.35 + 0.65 * abs(cos(Double($0) * 0.13)))) })
                        .frame(height: 36)
                    Waveform(level: 0.9, color: NTheme.accent).frame(height: 18)
                    Waveform(level: 0, color: NTheme.accent).frame(height: 18)
                }
            },
        ]
    }

    // MARK: - Controls

    private static var controls: [SnapshotScene] {
        [
            scene("design-buttons", 720, 330) {
                ForEach(NButton.Kind.allCases, id: \.self) { kind in
                    states { NButton(L("Continuar", "Continue"), symbol: "sparkles", kind: kind) {} }
                }
                HStack(spacing: NTheme.Space.m) {
                    ForEach(NButton.Size.allCases, id: \.self) { NButton(L("Tamanho", "Size"), kind: .primary, size: $0) {} }
                    NButton(L("Salvando", "Saving"), kind: .primary, isLoading: true) {}
                    NButton(L("Salvando", "Saving"), isLoading: true) {}
                }
            },
            scene("design-icon-buttons", 720, 280) {
                ForEach(NIconButton.Kind.allCases, id: \.self) { kind in
                    states { NIconButton("arrow.up", label: "", kind: kind, side: 32) {} }
                }
                HStack(spacing: NTheme.Space.m) {
                    NIconButton("pin.fill", label: "", isSelected: true) {}
                    NIconButton("mic.fill", label: "", kind: .surface, isLoading: true) {}
                    NIconButton("arrow.up", label: "", kind: .primary, side: 44) {}
                }
            },
            scene("design-navigation", 720, 330) {
                NPill(tabs, selection: 1, label: "") { _ in }
                NPill(tabs, selection: nil, label: "") { _ in }
                HStack(spacing: NTheme.Space.xl) {
                    NSegmented(views, selection: .constant(0), label: "").environment(\.nForcedState, ControlState(isFocused: true))
                    NSegmented(views, selection: .constant(0), label: "").disabled(true)
                }
                NSegmented(views, selection: .constant(1), label: "", fillsWidth: true)
                NStepDots(count: 3, current: 1)
            },
            scene("design-choices", 720, 330) {
                NChoice(
                    [NOption(0, L("Sólido", "Solid")), NOption(1, L("Gradiente", "Gradient")), NOption(2, L("Vidro", "Glass"), isEnabled: false)],
                    selection: .constant(1), label: ""
                ) { value in
                    LinearGradient(
                        colors: [.black, value == 0 ? .black : NTheme.accent.opacity(0.7)], startPoint: .top, endPoint: .bottom
                    )
                    .frame(width: 150, height: 92)
                }
                NStepSlider(levels, selection: .constant(2), label: "").frame(width: 360)
                NStepSlider(levels, selection: .constant(0), label: "").frame(width: 360)
                    .environment(\.nForcedState, ControlState(isFocused: true))
            },
            scene("design-files", 720, 250) {
                HStack(spacing: NTheme.Space.l) { ForEach(FileAttachment.Kind.allCases, id: \.self) { NFileIcon($0, height: 40) } }
                HStack(spacing: NTheme.Space.m) {
                    NFileChip(L("Contrato.pdf", "Contract.pdf"), kind: .document, detail: L("12 páginas", "12 pages"), onOpen: {})
                    NFileChip(L("Contrato.pdf", "Contract.pdf"), kind: .document, detail: L("12 páginas", "12 pages"), onOpen: {})
                        .environment(\.nForcedState, ControlState(isHovered: true))
                    NFileChip(L("Ligação com o cliente de ontem.m4a", "Yesterday's client call.m4a"), kind: .audio, detail: "22:05", onRemove: {})
                }
                HStack(spacing: NTheme.Space.m) {
                    NFileChip(L("Orçamento.xlsx", "Budget.xlsx"), kind: .sheet, detail: L("Lendo", "Reading"), status: .busy, onRemove: {})
                    NFileChip(
                        L("Salários.xlsx", "Salaries.xlsx"), kind: .sheet, detail: FileReadingError.locked.localizedDescription, status: .problem, onRemove: {}
                    )
                }
            },
            scene("design-effort", 800, 430) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: NTheme.Space.xl), count: 3), spacing: NTheme.Space.l) {
                    NEffortSlider(model: DesignSamples.models[0], effort: .constant(.medium))
                    NEffortSlider(model: DesignSamples.models[0], effort: .constant(.high))
                    ForEach(DesignSamples.models.filter { $0.ref.backend != .geminiAPI }) { model in
                        NEffortSlider(model: model, effort: .constant(model.efforts.last))
                    }
                }
                // A still picture of the drawings, always the same one.
                .environment(\.nocthlyReduceMotion, true)
            },
            scene("design-effort-gemini", 800, 340) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: NTheme.Space.xl), count: 3), spacing: NTheme.Space.l) {
                    ForEach(DesignSamples.models.filter { $0.ref.backend == .geminiAPI }) { model in
                        NEffortSlider(model: model, effort: .constant(model.efforts.last))
                    }
                }
                .environment(\.nocthlyReduceMotion, true)
            },
            scene("design-effort-chips", 800, 190) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 4), alignment: .leading, spacing: NTheme.Space.m) {
                    ForEach(DesignSamples.models) { model in NModelChip(model: model, effort: model.efforts.last, isOpen: false) {} }
                    NModelChip(model: DesignSamples.models[0], effort: .medium, isOpen: false) {}
                    NModelChip(model: nil, effort: nil, isOpen: false) {}
                }
                .environment(\.nocthlyReduceMotion, true)
            },
            scene("design-keys", 720, 200) {
                HStack(spacing: NTheme.Space.xxxl) {
                    NKeycaps("⌃⌥N")
                    NKeycaps("⌃⌥N", pressed: ["⌃", "⌥"])
                    NCheckmark(size: 28)
                    NStatusDot(label: "")
                    NStatusDot(NTheme.accent, isLive: true, label: "")
                }
                Text(L("Lendo a agenda…", "Reading the calendar…")).nText(.reading).nShimmer()
            },
            scene("design-fields", 720, 460) {
                HStack(alignment: .top, spacing: NTheme.Space.xl) {
                    VStack(spacing: NTheme.Space.l) {
                        NTextField("Marina", text: .constant(""), label: L("Nome", "Name"))
                        NTextField("", text: .constant("Marina Alves"), label: L("Com foco", "Focused"), symbol: "person")
                            .environment(\.nForcedState, ControlState(isFocused: true))
                        NTextField(
                            "", text: .constant("nocthly"), label: L("Endereço", "Address"),
                            error: L("Comece com https://", "Start with https://")
                        )
                        NTextField("", text: .constant(L("Desativado", "Disabled"))).disabled(true)
                        NTextField(L("Como te chamam?", "What do people call you?"), text: .constant(""), size: .large)
                        NTextField("", text: .constant("Marina"), size: .display)
                    }
                    VStack(spacing: NTheme.Space.l) {
                        NSecureField(L("Cole sua chave", "Paste your key"), text: .constant(""), label: L("Chave", "Key"))
                        NSecureField("", text: .constant("0123456789"), label: L("Chave salva", "Saved key"))
                        NTextArea(L("Pergunte qualquer coisa…", "Ask anything…"), text: .constant(""))
                        NTextArea("", text: .constant(L(
                            "Uma mensagem maior,\ncom três linhas,\nque faz o campo crescer.",
                            "A longer message,\nwith three lines,\nthat makes the field grow."
                        )))
                    }
                }
            },
            // Each with the keyboard in the empty field, over the same words typed: both stand on the same line.
            scene("design-field-keyboard", 420, 110) { emptyAndTyped { NTextField($0, text: $1) } },
            scene("design-field-keyboard-large", 420, 130) { emptyAndTyped { NTextField($0, text: $1, size: .large) } },
            scene("design-field-keyboard-display", 420, 130) { emptyAndTyped { NTextField($0, text: $1, size: .display) } },
            scene("design-field-keyboard-secure", 420, 110) { emptyAndTyped { NSecureField($0, text: $1) } },
            scene("design-field-keyboard-search", 420, 110) { emptyAndTyped { NSearchField($0, text: $1) } },
            scene("design-settings", 720, 430) {
                HStack(alignment: .top, spacing: NTheme.Space.xxl) {
                    VStack(alignment: .leading, spacing: NTheme.Space.l) {
                        NToggle(L("Esconder da tela compartilhada", "Hide from screen sharing"), isOn: .constant(true))
                        NToggle(
                            L("Abrir ao iniciar", "Open at login"),
                            detail: L("O Nocthly fica esperando no notch.", "Nocthly waits in the notch."), isOn: .constant(false)
                        )
                        NToggle(L("Indisponível", "Unavailable"), isOn: .constant(true)).disabled(true)
                        NToggle(L("Com foco", "Focused"), isOn: .constant(true))
                            .environment(\.nForcedState, ControlState(isFocused: true))
                        NPicker(views, selection: .constant(1), label: "")
                        NPicker(views, selection: .constant(9), label: "", placeholder: L("Escolha um modelo", "Pick a model"), fillsWidth: true)
                    }
                    VStack(alignment: .leading, spacing: NTheme.Space.l) {
                        NSlider(value: .constant(0.35), label: L("Transparência", "Translucency")) { "\(Int($0 * 100))%" }
                        NSlider(value: .constant(1), label: L("Com foco", "Focused"))
                            .environment(\.nForcedState, ControlState(isFocused: true))
                        NSlider(value: .constant(0), label: L("Desativado", "Disabled")).disabled(true)
                        HStack {
                            NMenu(L("Modelo", "Model"), symbol: "cpu", items: menuItems)
                            NMenu(icon: "ellipsis", label: "", items: menuItems)
                        }
                    }
                }
            },
            scene("design-feedback", 720, 440) {
                ForEach(NBanner.Kind.allCases, id: \.self) { kind in
                    NBanner(
                        L("A conexão caiu", "The connection dropped"),
                        message: kind == .info ? nil : L("Tentando de novo em 8 segundos.", "Trying again in 8 seconds."), kind: kind,
                        actionTitle: kind == .success ? nil : L("Tentar agora", "Try now"), action: {}, onClose: {}
                    )
                }
                HStack(spacing: NTheme.Space.m) {
                    NSpinner()
                    NSpinner(size: 28, color: NTheme.accent)
                    NShortcutHint("⌃⌥N")
                    NShortcutHint("⌘ Return")
                    TooltipBubble(text: L("Fixar painel", "Pin panel"))
                }
            },
        ]
    }

    // MARK: - Screens

    private static var screens: [SnapshotScene] {
        let notch = NotchModel()
        return [
            SnapshotScene("design-screen", size: CGSize(width: NotchLayout.panelWidth, height: 300)) {
                NScreen(notch, title: L("Reuniões", "Meetings")) {
                    NSearchField(text: .constant(""), collapses: true)
                    NIconButton("plus", label: "") {}
                } content: {
                    listRows.padding(.horizontal, NTheme.Space.inset).padding(.top, NTheme.Space.s)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
                .nocthlyEnvironment()
            },
            SnapshotScene("design-screen-detail", size: CGSize(width: NotchLayout.panelWidth, height: 300)) {
                NScreen(notch, back: NBack(L("Reuniões", "Meetings")) {}) {
                    NIconButton("square.and.arrow.up", label: "") {}
                    NMenu(icon: "ellipsis", label: "", items: menuItems)
                } content: {
                    VStack(alignment: .leading, spacing: NTheme.Space.s) {
                        Text(L("Revisão de lançamento", "Launch review")).nText(.heading)
                        Text(L("Hoje, 10:00 · 48 min", "Today, 10:00 · 48 min")).nText(.caption, NTheme.textSecondary)
                    }
                    .padding(.horizontal, NTheme.Space.inset).padding(.top, NTheme.Space.m)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .nocthlyEnvironment()
            },
        ]
    }

    // MARK: - Things that float

    private static var panels: [SnapshotScene] {
        [
            scene("design-menu", 560, 380) {
                HStack(alignment: .top) {
                    NMenu(menuItems, label: "", startsOpen: true) { isOpen in
                        MenuTrigger(title: L("Modelo", "Model"), symbol: "cpu", isOpen: isOpen, isIcon: false)
                    }
                    Spacer()
                    NMenu(menuItems, label: "", alignment: .trailing, startsOpen: true) { isOpen in
                        MenuTrigger(title: "", symbol: "ellipsis", isOpen: isOpen, isIcon: true)
                    }
                }
                Spacer()
            },
            scene("design-projects", 560, 340) {
                HStack(alignment: .top) {
                    NMenu(projectItems, label: "", width: 236, startsOpen: true) { isOpen in
                        SwitcherLabel(project: DesignSamples.projects[0], name: DesignSamples.projects[0].name, isOpen: isOpen)
                    }
                    Spacer()
                    SwitcherLabel(project: nil, name: L("Tudo", "Everything"), isOpen: false)
                    SwitcherLabel(project: DesignSamples.projects[2], name: DesignSamples.projects[2].name, isOpen: false)
                }
                Spacer()
            },
            scene("design-menu-long", 560, 240) {
                NMenu((1...24).map { number in NMenuItem("\(L("Item", "Item")) \(number)", isSelected: number == 2) {} }, label: "", startsOpen: true) { isOpen in
                    MenuTrigger(title: L("Lista longa", "Long list"), symbol: nil, isOpen: isOpen, isIcon: false)
                }
                Spacer()
            },
            scene("design-confirm", 560, 260) {
                listRows
            } overlay: {
                $0.nConfirm(
                    isPresented: .constant(true), title: L("Enviar a mensagem?", "Send the message?"),
                    message: L("Theo Brandt vai receber agora.", "Theo Brandt will get it now."), confirmTitle: L("Enviar", "Send")
                ) {}
            },
            scene("design-confirm-destructive", 560, 260) {
                listRows
            } overlay: {
                $0.nConfirm(
                    isPresented: .constant(true), title: L("Apagar a reunião?", "Delete the meeting?"),
                    message: L("A transcrição e o resumo também saem deste Mac.", "Its transcript and summary also leave this Mac."),
                    confirmTitle: L("Apagar", "Delete"), isDestructive: true
                ) {}
            },
            scene("design-toast", 560, 260) {
                listRows
            } overlay: {
                $0.nToast(.constant(NToastItem(L("Nota apagada", "Note deleted"), symbol: "trash") {}))
            },
        ]
    }

    @ViewBuilder private static func emptyAndTyped(@ViewBuilder _ field: (String, Binding<String>) -> some View) -> some View {
        let words = L("Nome de um projeto", "Name of a project")
        field(words, .constant("")).environment(\.nForcedState, ControlState(isFocused: true)).keyboardInFirstField()
        field("", .constant(words))
    }

    // MARK: - Lists, cards and text

    private static var content: [SnapshotScene] {
        [
            scene("design-list", 420, 420) {
                NSegmented(views, selection: .constant(0), label: "", fillsWidth: true)
                NSearchField(text: .constant(""))
                NScroll {
                    VStack(spacing: 0) {
                        ForEach(0..<14, id: \.self) { index in
                            NRow("\(L("Item da lista", "List item")) \(index + 1)", showsDivider: true, action: {}) {
                                Image(systemName: "sparkles")
                            } trailing: {
                                Text(verbatim: "0\(index % 10):47")
                            }
                        }
                    }
                }
            },
            scene("design-search", 420, 120) {
                NSearchField(text: .constant(L("lançamento", "launch"))).environment(\.nForcedState, ControlState(isFocused: true))
                NSearchField(text: .constant("")).disabled(true)
            },
            scene("design-rows", 560, 420) {
                VStack(spacing: 2) {
                    ForEach(Array(allStates.enumerated()), id: \.offset) { _, state in
                        row(state.name).environment(\.nForcedState, state.value).disabled(state.value == nil && state.isDisabled)
                    }
                    row(L("selecionada", "selected"), isSelected: true)
                    NRow(L("Sem ação", "No action"), trailing: { NToggle(label: "", isOn: .constant(true)) })
                }
            },
            scene("design-expandable", 560, 300) {
                VStack(spacing: 0) {
                    expandable("Gmail", "gmail", isOpen: true)
                    expandable("Notion", "notion", isOpen: false, arrow: .whenActive).environment(\.nForcedState, ControlState(isHovered: true))
                    expandable("Slack", "slack", isOpen: false, arrow: .whenActive)
                }
            },
            scene("design-empty", 720, 260) {
                HStack {
                    NEmptyState(L("Nenhuma nota ainda", "No notes yet"), message: L("Escreva a primeira ou dite uma ideia.", "Write the first one or dictate an idea."), actionTitle: L("Nova nota", "New note")) {}
                    NEmptyState(L("Nada encontrado", "Nothing found"), symbol: "magnifyingglass")
                }
            },
            scene("design-markdown", 560, 480) { NScroll { MarkdownView(DesignSamples.markdown) } },
            scene("design-markdown-code", 560, 400) { MarkdownView(DesignSamples.code, onCopy: { _ in }) },
            scene("design-markdown-streaming", 560, 200) {
                MarkdownView(String(DesignSamples.markdown.prefix(150)), isStreaming: true)
                NocthlyFace(mood: .thinking, isActive: false).frame(height: 18)
            },
        ]
    }

    // MARK: - Pieces

    private static func scene(
        _ name: String, _ width: CGFloat, _ height: CGFloat, @ViewBuilder content: () -> some View
    ) -> SnapshotScene {
        scene(name, width, height, content: content) { $0 }
    }

    /// `overlay` wraps the finished page, for things presented over all of it.
    private static func scene(
        _ name: String, _ width: CGFloat, _ height: CGFloat, @ViewBuilder content: () -> some View,
        overlay: (AnyView) -> some View
    ) -> SnapshotScene {
        let page = VStack(alignment: .leading, spacing: NTheme.Space.l) { content() }
            .padding(NTheme.Space.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        let view = overlay(AnyView(page)).nocthlyEnvironment()
        return SnapshotScene(name, size: CGSize(width: width, height: height)) { view }
    }

    private static func caption(_ text: String) -> some View {
        Text(text).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
    }

    private struct NamedState {
        var name: String
        var value: ControlState?
        var isDisabled = false
    }

    private static var allStates: [NamedState] {
        [
            NamedState(name: L("normal", "normal"), value: nil),
            NamedState(name: L("ponteiro", "hovered"), value: ControlState(isHovered: true)),
            NamedState(name: L("pressionado", "pressed"), value: ControlState(isHovered: true, isPressed: true)),
            NamedState(name: L("com foco", "focused"), value: ControlState(isFocused: true)),
            NamedState(name: L("desativado", "disabled"), value: nil, isDisabled: true),
        ]
    }

    /// The same control side by side in every state.
    private static func states(@ViewBuilder _ control: () -> some View) -> some View {
        let control = control()
        return HStack(spacing: NTheme.Space.m) {
            ForEach(Array(allStates.enumerated()), id: \.offset) { _, state in
                control.environment(\.nForcedState, state.value).disabled(state.isDisabled)
            }
        }
    }

    private static func expandable(_ name: String, _ id: String, isOpen: Bool, arrow: NDisclosure = .always) -> some View {
        NExpandableRow(contents: "", isOpen: isOpen, arrow: arrow, onToggle: {}) {
            HStack(spacing: NTheme.Space.m) {
                ServiceIcon(id: id, name: name)
                Text(name).nText(.label, NTheme.textPrimary)
            }
        } controls: { _ in
            NStatusDot(label: "")
        } content: {
            ForEach(["ana@exemplo.com", "ana@acme.exemplo"], id: \.self) { account in
                NPlainRow(height: 34, action: {}) { Text(account).nText(.body, NTheme.textPrimary) } controls: { _ in
                    NToggle(label: "", isOn: .constant(true))
                }
            }
            .padding(.leading, NTheme.Space.xxxl)
        }
    }

    private static func row(_ title: String, isSelected: Bool = false) -> some View {
        NRow(title, subtitle: L("Uma linha de apoio", "A supporting line"), isSelected: isSelected, action: {}) {
            Image(systemName: "doc.text").foregroundStyle(NTheme.textSecondary)
        } trailing: {
            Text(verbatim: "10:42")
        } actions: {
            NIconButton("trash", label: "") {}
        }
    }

    private static var listRows: some View {
        VStack(spacing: 2) { ForEach(0..<4, id: \.self) { row("\(L("Reunião", "Meeting")) \($0 + 1)") } }
    }

    private static func background(_ name: String, _ kind: AppSettings.Appearance.Background, _ translucency: Double) -> some View {
        var appearance = AppSettings.Appearance()
        appearance.background = kind
        appearance.translucency = translucency
        return NotchBackground(appearance: appearance, topRadius: 14, bottomRadius: 26, notchHeight: 32)
            // Something to see through it. What really lies behind the window is not in the picture.
            .background { LinearGradient(colors: [.orange, .pink, .blue], startPoint: .leading, endPoint: .trailing) }
            .overlay(alignment: .bottom) { caption(name).padding(.bottom, NTheme.Space.l) }
    }

    private static var tabs: [NOption<Int>] {
        [
            NOption(0, L("Início", "Home"), symbol: "house"),
            NOption(1, L("Assistente", "Assistant"), symbol: "sparkles"),
            NOption(2, L("Reuniões", "Meetings"), symbol: "waveform", hasBadge: true),
            NOption(3, L("Notas", "Notes"), symbol: "note.text"),
            NOption(4, L("Capturas", "Captures"), symbol: "camera.viewfinder", isEnabled: false),
        ]
    }

    private static var levels: [NOption<Int>] {
        [
            NOption(0, L("Baixo", "Low")), NOption(1, L("Médio", "Medium")), NOption(2, L("Alto", "High")), NOption(3, L("Máximo", "Maximum")),
        ]
    }

    private static var views: [NOption<Int>] {
        [
            NOption(0, L("Próximas", "Upcoming")),
            NOption(1, L("Passadas", "Past")),
            NOption(2, L("Arquivo", "Archive"), isEnabled: false),
        ]
    }

    private static var projectItems: [NMenuItem] {
        [.project(nil, title: L("Tudo", "Everything")) {}]
            + DesignSamples.projects.enumerated().map { index, project in .project(project, isSelected: index == 0) {} }
            + [.separator, NMenuItem(L("Novo projeto", "New project"), symbol: "folder.badge.plus") {}]
    }

    private static var menuItems: [NMenuItem] {
        [
            .header(L("Modelo", "Model")),
            NMenuItem("Claude", service: "claude", detail: L("Pensa antes de responder", "Thinks before answering"), isSelected: true) {},
            NMenuItem("GPT", service: "openai", detail: L("Para perguntas curtas", "For short questions")) {},
            NMenuItem(L("No aparelho", "On device"), symbol: "laptopcomputer", isEnabled: false) {},
            .separator,
            NMenuItem(L("Copiar conversa", "Copy conversation"), symbol: "doc.on.doc", shortcut: "⌘C") {},
            NMenuItem(L("Apagar", "Delete"), symbol: "trash", isDestructive: true) {},
        ]
    }
}

private struct ThemeGallery: View {
    var body: some View {
        HStack(alignment: .top, spacing: NTheme.Space.xxxl) {
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                ForEach(NTextStyle.allCases, id: \.self) { style in
                    Text(verbatim: style == .hero ? "10:42" : "\(style)".capitalized + " \(style.size.formatted())").nText(style)
                }
                Text(verbatim: "01:23:45").font(NTheme.Fonts.number())
                Text(verbatim: "Ação, coração, ünïcode 0123456789").nText(.reading)
            }
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                Text(verbatim: "Primary").foregroundStyle(NTheme.textPrimary)
                Text(verbatim: "Secondary").foregroundStyle(NTheme.textSecondary)
                Text(verbatim: "Tertiary").foregroundStyle(NTheme.textTertiary)
                Text(verbatim: "Accent").foregroundStyle(NTheme.accent)
                Text(verbatim: "Success").foregroundStyle(NTheme.success)
                Text(verbatim: "Warning").foregroundStyle(NTheme.warning)
                Text(verbatim: "Danger").foregroundStyle(NTheme.danger)
            }
            VStack(spacing: NTheme.Space.s) {
                ForEach(Array([NTheme.surface, NTheme.surfaceActive, NTheme.surfacePressed, NTheme.surfaceRaised].enumerated()), id: \.offset) { _, color in
                    RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous).fill(color).frame(height: 40)
                }
            }
        }
    }
}
