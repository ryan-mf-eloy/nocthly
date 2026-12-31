import NocthlyCore
import NocthlyDesign
import SwiftUI

struct ClipboardSection: View {
    @Bindable var model: SettingsModel

    private var options: ClipboardOptions { model.clipboard }

    var body: some View {
        @Bindable var settings = model.settings
        let isOn = settings.settings.clipboard.isEnabled
        SettingsPage {
            SettingsLines {
                NToggle(
                    SettingID.clipboardHistory.title, detail: L("Fica só neste Mac", "Stays on this Mac only"), isOn: $settings.settings.clipboard.isEnabled
                )
                .settingsLine()
                .setting(.clipboardHistory)
                if isOn { going.setting(.clipboardPause).transition(.opacity) }
                days.setting(.clipboardDays)
                NToggle(
                    SettingID.clipboardPreviews.title, detail: L("O site vê uma visita deste Mac", "The site sees a visit from this Mac"),
                    isOn: $settings.settings.clipboard.previewsLinks
                )
                .settingsLine()
                .setting(.clipboardPreviews)
            }
            VStack(alignment: .leading, spacing: NTheme.Space.xs) {
                SettingsGroup(L("Nunca é guardado", "Never saved")) {
                    NToggle(
                        SettingID.clipboardSecrets.title, detail: L("Chaves, cartões e senhas soltas", "Keys, cards and loose passwords"),
                        isOn: $settings.settings.clipboard.refusesSecrets
                    )
                    .settingsLine()
                    .setting(.clipboardSecrets)
                    LeftOutApps(model: model).setting(.clipboardApps)
                }
                CaptionText(L(
                    "Se o macOS não diz de qual app veio, uma senha só sai do histórico quando esse app esvazia a área de transferência. Na dúvida, pause antes.",
                    "If macOS does not say which app it came from, a password only leaves the history when that app empties the clipboard. When in doubt, pause first."
                ))
            }
            SettingsLines { erasure.setting(.clipboardErasure) }
        }
        .nAnimation(.control, value: isOn)
        .nAnimation(.control, value: options.status?.state)
        .modifier(ShorteningQuestion(options: options))
        .modifier(ErasureQuestion(model: model))
        .task { await options.watch() }
        .task { await options.load() }
        .task { await model.erasure.load() }
    }

    // MARK: - Pausing

    @ViewBuilder
    private var going: some View {
        switch options.status?.state {
        case .blocked:
            SettingsRow(
                L("O macOS está bloqueando", "macOS is blocking this"), detail: L("Permita sempre o Nocthly nos Ajustes do Sistema", "Always allow Nocthly in System Settings"),
                isWarning: true
            ) {
                NButton(L("Abrir", "Open"), size: .small) { options.openSystemSettings() }
                    .accessibilityLabel(L("Abrir Ajustes do Sistema", "Open System Settings"))
            }
        case .paused(let date):
            SettingsRow(ClipboardWords.paused(until: date)) {
                NButton(L("Voltar a guardar", "Resume"), size: .small) { options.resume() }
            }
        case .watching, .off, nil:
            SettingsRow(SettingID.clipboardPause.title) {
                HStack(spacing: NTheme.Space.s) {
                    NButton(L("Por uma hora", "For an hour"), size: .small) { options.pause(for: 3_600) }
                    NButton(L("Até eu religar", "Until I say so"), size: .small) { options.pause(for: nil) }
                }
            }
        }
    }

    // MARK: - Keeping

    private var days: some View {
        let current = model.settings.settings.clipboard.keepsDays
        return SettingsRow(
            SettingID.clipboardDays.title, detail: L("Os fixados ficam. Até 1.000 itens.", "Pinned ones stay. Up to 1,000 items.")
        ) {
            NSegmented(
                ClipboardWords.days(current: current),
                selection: Binding(get: { current }, set: { days in Task { await options.keep(for: days) } }),
                label: SettingID.clipboardDays.title
            )
        }
    }

    // MARK: - Erasing

    private var erasure: some View {
        let count = model.erasure.count?.clips
        return VStack(alignment: .leading, spacing: 0) {
            SettingsRow(SettingID.clipboardErasure.title) {
                HStack(spacing: NTheme.Space.m) {
                    if let count {
                        Text(count.formatted(.number.locale(AppLanguage.current.locale)))
                            .font(NTheme.Fonts.number()).foregroundStyle(NTheme.textSecondary).contentTransition(.numericText())
                    }
                    NButton(L("Apagar", "Erase"), size: .small, isLoading: model.erasure.erasing == .clips) { model.erasure.asking = .clips }
                        .disabled(model.erasure.erasing != nil || (count ?? 0) == 0)
                        .accessibilityLabel(SettingID.clipboardErasure.title)
                }
            }
            if let problem = model.erasure.problem { ProblemText(problem).padding(.bottom, NTheme.Space.s) }
        }
    }
}

nonisolated enum ClipboardWords {
    static func paused(until date: Date?) -> String {
        guard let date else { return L("Pausado", "Paused") }
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLanguage.current.locale))
        return L("Pausado até \(time)", "Paused until \(time)")
    }

    /// The usual ones, and the one in use when it is another.
    static func days(current: Int) -> [NOption<Int>] {
        let limited = Set(ClipboardOptions.choices + [current]).filter { $0 > 0 }.sorted()
        return limited.map { NOption($0, days($0)) } + [NOption(0, L("Nunca", "Never"))]
    }

    static func days(_ days: Int) -> String { days == 1 ? L("1 dia", "1 day") : L("\(days) dias", "\(days) days") }

    static func question(_ shortening: ClipboardOptions.Shortening) -> String {
        guard let number = shortening.count else { return L("Apagar os itens mais antigos?", "Erase the older items?") }
        let count = number.formatted(.number.locale(AppLanguage.current.locale))
        return number == 1
            ? L("Apagar 1 item copiado?", "Erase 1 copied item?") : L("Apagar \(count) itens copiados?", "Erase \(count) copied items?")
    }

    static func consequence(_ shortening: ClipboardOptions.Shortening) -> String {
        let days = days(shortening.days)
        return L("Foram copiados há mais de \(days). Os fixados ficam. Não dá para desfazer.", "They were copied more than \(days) ago. Pinned ones stay. This cannot be undone.")
    }
}

/// Keeping for less time erases what is already older.
private struct ShorteningQuestion: ViewModifier {
    @Bindable var options: ClipboardOptions

    func body(content: Content) -> some View {
        let shortening = options.shortening ?? .init(days: 1, count: 1)
        content.nConfirm(
            isPresented: $options.isShortening, title: ClipboardWords.question(shortening), message: ClipboardWords.consequence(shortening),
            confirmTitle: L("Apagar", "Erase"), isDestructive: true
        ) { options.shorten(to: shortening.days) }
    }
}

/// The apps nothing is kept from: the password managers of this Mac, and the ones the person chose.
private struct LeftOutApps: View {
    let model: SettingsModel

    var body: some View {
        @Bindable var options = model.clipboard
        let always = options.always, chosen = options.chosen
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            HStack(spacing: NTheme.Space.m) {
                SettingsText(SettingID.clipboardApps.title, detail: L("Os de senhas, sempre", "Password managers, always"))
                Spacer(minLength: NTheme.Space.s)
                NButton(L("Adicionar", "Add"), size: .small) { options.isChoosing.toggle() }
                    .accessibilityLabel(L("Deixar um app de fora", "Add an app to leave out"))
                    .nPopover(isPresented: $options.isChoosing, alignment: .trailing) { AppChooser(options: options) }
            }
            // The names come with the apps, so nothing is shown with half of them.
            if options.apps != nil, !(always.isEmpty && chosen.isEmpty) {
                WrapLayout(spacing: 6) {
                    ForEach(always) { AlwaysOut(app: $0) }
                    ForEach(chosen) { app in
                        Chip(title: app.name, label: L("\(app.name). Voltar a guardar", "\(app.name). Save again")) {
                            model.stopLeavingOut(app)
                        } icon: {
                            NAppIcon(app.id, name: app.name, size: 16)
                        }
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity)
            }
        }
        .settingsLine()
        .nAnimation(.control, value: chosen)
        .nAnimation(.control, value: options.apps == nil)
    }
}

/// Like the ones that can be taken out, without the way to.
private struct AlwaysOut: View {
    let app: MacApp

    var body: some View {
        HStack(spacing: 6) {
            NAppIcon(app.id, name: app.name, size: 16)
            Text(app.name).nText(.label, NTheme.textSecondary).lineLimit(1)
            Image(systemName: "lock.fill").font(NTheme.Fonts.symbol(8, weight: .medium)).foregroundStyle(NTheme.textTertiary)
        }
        .padding(.trailing, 6)
        .frame(minHeight: NTheme.minimumTarget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("\(app.name), sempre de fora", "\(app.name), always left out"))
    }
}

/// The apps of this Mac, the open ones first. Stays open to choose several.
private struct AppChooser: View {
    @Bindable var options: ClipboardOptions

    var body: some View {
        let (open, others) = options.candidates
        VStack(spacing: NTheme.Space.xs) {
            NSearchField(L("Buscar app", "Find an app"), text: $options.query, onSubmit: {
                if let first = (open + others).first { options.toggle(first) }
            })
            .padding(.horizontal, NTheme.Space.s)
            if open.isEmpty, others.isEmpty {
                Text(options.apps == nil ? "" : L("Nenhum app com esse nome", "No app by that name"))
                    .nText(.body, NTheme.textSecondary).frame(maxHeight: .infinity)
            } else {
                NScroll(fade: 12) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        group(L("Abertos", "Open"), open)
                        group(open.isEmpty ? nil : L("Outros", "Others"), others)
                    }
                }
            }
        }
        .padding(NTheme.Space.s)
        // Less where there is no room for all of it: above a row, the search would end up behind the camera housing.
        .frame(width: 252)
        .frame(maxHeight: 268)
    }

    @ViewBuilder
    private func group(_ title: String?, _ apps: [MacApp]) -> some View {
        if !apps.isEmpty {
            if let title {
                Text(title).nText(.caption, NTheme.textSecondary).padding(.horizontal, NTheme.Space.s).padding(.top, NTheme.Space.s)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(apps) { app in
                let isLeftOut = options.isLeftOut(app)
                NRow(app.name) {
                    options.toggle(app)
                } leading: {
                    NAppIcon(app.id, name: app.name, size: 20).accessibilityHidden(true)
                } trailing: {
                    if isLeftOut { Image(systemName: "checkmark").font(NTheme.Fonts.symbol(10, weight: .semibold)).foregroundStyle(NTheme.textPrimary) }
                }
                .accessibilityAddTraits(isLeftOut ? .isSelected : [])
                // The highlight goes beyond the row.
                .padding(.horizontal, NTheme.Space.s)
            }
        }
    }
}
