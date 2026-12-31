import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What is spoken, and what else it could be. While another one gets ready, it says so.
struct LanguageChip: View {
    /// `nil` when the engine understands any, and then there is nothing to choose.
    let selected: String?
    var next: LiveMeeting.NextLanguage?
    /// The engine also understands the others.
    let isMain: Bool
    var isCompact = false
    let onSelect: @MainActor (String) -> Void

    var body: some View {
        if let current = next?.locale ?? selected {
            NMenu(items(current), label: title, alignment: isCompact ? .trailing : .leading) { isOpen in
                if isCompact {
                    CodeLabel(code: code(of: current), next: next, isOpen: isOpen)
                } else {
                    NChipLabel(SpokenLanguages.shortName(of: current), isOpen: isOpen, maximum: 170) { globe }
                }
            }
            .nTooltip(isCompact ? help(current) : "")
            .accessibilityValue(help(current))
            .nAnimation(.control, value: current)
        } else if !isCompact {
            HStack(spacing: 5) {
                globe
                Text(L("Qualquer idioma", "Any language")).nText(.body, NTheme.textSecondary)
            }
            .padding(.leading, 6)
            .frame(height: NTheme.minimumTarget)
            .accessibilityElement(children: .combine)
        }
    }

    private var globe: some View {
        Image(systemName: "globe").font(NTheme.Fonts.symbol(12)).foregroundStyle(NTheme.textSecondary).frame(width: 18, height: 18)
            .accessibilityHidden(true)
    }

    private var title: String { isMain ? L("Idioma principal", "Main language") : L("Idioma falado", "Spoken language") }

    private func help(_ current: String) -> String {
        let name = SpokenLanguages.name(of: current)
        guard let next else { return name }
        return next.progress == nil ? L("Trocando para \(name)", "Changing to \(name)") : L("Baixando \(name)", "Downloading \(name)")
    }

    private func items(_ current: String) -> [NMenuItem] {
        [.header(title)] + SpokenLanguages.identifiers(with: current).map { locale in
            NMenuItem(SpokenLanguages.name(of: locale), isSelected: locale == current) { onSelect(locale) }
        }
    }

    private func code(of locale: String) -> String { locale.prefix { $0.isLetter }.uppercased() }
}

/// Two letters, and how much of a download is here.
private struct CodeLabel: View {
    let code: String
    let next: LiveMeeting.NextLanguage?
    let isOpen: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text(code).nText(.caption, isOpen ? NTheme.textPrimary : NTheme.textSecondary).contentTransition(.opacity)
            if let next {
                if let progress = next.progress {
                    Text("\(Int((min(max(progress, 0), 1) * 100).rounded()))%").font(NTheme.Fonts.number(11, weight: .regular))
                        .foregroundStyle(NTheme.textPrimary).contentTransition(.numericText())
                } else {
                    NSpinner(size: 10)
                }
            }
        }
        .padding(.horizontal, 6)
        .frame(minWidth: NTheme.minimumTarget, minHeight: NTheme.minimumTarget)
        .background(NTheme.textPrimary.opacity(isOpen ? 0.14 : 0), in: Capsule())
        .fixedSize()
    }
}
