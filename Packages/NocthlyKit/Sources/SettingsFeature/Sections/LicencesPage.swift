import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What Nocthly is made with, and the full text of each licence.
struct LicencesPage: View {
    let system: any SystemActions
    /// The file with the texts.
    let file: URL?
    @State private var licences: [Licence] = []
    @State private var open: Set<Licence.ID> = []

    var body: some View {
        NScroll {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text(SettingID.licences.title).nText(.heading, NTheme.textPrimary).accessibilityAddTraits(.isHeader)
                HStack(spacing: NTheme.Space.m) {
                    Text(L("O Nocthly é aberto, sob a licença MIT.", "Nocthly is open source, under the MIT License."))
                        .nText(.body, NTheme.textSecondary)
                    if let page = AppLinks.license { LinkButton(L("Ler", "Read it")) { system.open(page) } }
                }
                .padding(.bottom, NTheme.Space.s)
                ForEach(licences) { licence in
                    LicenceRow(licence: licence, system: system, isOpen: $open[holds: licence.id])
                    NDivider()
                }
            }
            .padding(.horizontal, NTheme.Space.inset)
            .padding(.bottom, NTheme.Space.xxl)
        }
        .task { licences = await Licences.load(file) }
    }
}

private struct LicenceRow: View {
    let licence: Licence
    let system: any SystemActions
    @Binding var isOpen: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: NTheme.Space.s) {
                if licence.texts.isEmpty { heading(isHovered: false) } else {
                    SurfaceButton { isOpen.toggle() } label: { heading(isHovered: $0) }
                        .accessibilityValue(isOpen ? L("aberta", "expanded") : L("fechada", "collapsed"))
                }
                if let page = licence.page {
                    NIconButton("arrow.up.right", label: L("Abrir \(licence.name)", "Open \(licence.name)")) { system.open(page) }
                        .padding(.trailing, -NTheme.Space.s)
                }
            }
            if isOpen {
                ForEach(Array(licence.texts.enumerated()), id: \.offset) { _, text in
                    Text(text).nText(.code, NTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, NTheme.Space.s)
                }
                .transition(.opacity)
            }
        }
        .nAnimation(.control, value: isOpen)
    }

    private func heading(isHovered: Bool) -> some View {
        HStack(spacing: NTheme.Space.s) {
            Text(licence.name).nText(.body, NTheme.textPrimary)
            Spacer(minLength: NTheme.Space.s)
            Text(licence.kind).nText(.caption, isHovered ? NTheme.textPrimary : NTheme.textSecondary)
        }
        // The kinds stay in one column, with a page to open or not.
        .padding(.trailing, licence.page == nil ? NTheme.minimumTarget : 0)
        .frame(maxWidth: .infinity, minHeight: NTheme.Space.row)
    }
}

private extension Set {
    subscript(holds element: Element) -> Bool {
        get { contains(element) }
        set { if newValue { insert(element) } else { remove(element) } }
    }
}
