import NocthlyCore
import NocthlyDesign
import SwiftUI

/// One folder for everything the person keeps as files. A drive is a place like the Mac: one click, no account.
struct StorageSection: View {
    @Bindable var model: SettingsModel

    private var storage: StorageModel { model.storage }

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage {
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                StoragePlaces(storage: storage) { model.choose($0) }
                FolderLine(
                    url: storage.folder, root: storage.chosen?.root, onChoose: { model.chooseFolder(for: .general) },
                    onReveal: { model.services.system.revealInFinder($0) }, onReset: leave
                )
                if let problem = storage.problem { offline(problem).transition(.opacity) }
                if let offer = storage.offer {
                    MoveOffer(offer: offer, onMove: { model.bringFiles() }, onDismiss: { storage.dismissOffer() }).transition(.opacity)
                }
            }
            .setting(.place)
            .nAnimation(.control, value: storage.isAvailable)
            .nAnimation(.control, value: storage.offer)
            SettingsLines {
                NToggle(
                    SettingID.meetingImages.title,
                    detail: settings.settings.storage.keepsMeetings
                        ? L("Imagens, notas e transcrição", "Images, notes and transcript")
                        : L("Ao ligar, as antigas também vão", "Turning it on saves the older ones too"),
                    isOn: $settings.settings.storage.keepsMeetings
                )
                .settingsLine().setting(.meetingImages)
                captures.setting(.captureFiles)
                notes($settings.settings.storage.keepsNotes).setting(.noteFiles)
            }
        }
        .task(id: storage.folder) { await storage.check() }
        .modifier(FolderPicking(model: model))
    }

    private var leave: (@MainActor () -> Void)? {
        guard storage.isOwnFolderHere else { return nil }
        return { storage.use(nil) }
    }

    /// Nothing is lost meanwhile. The app writes on this Mac what the folder does not take.
    private func offline(_ problem: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.s) {
            NStatusDot(NTheme.warning, label: L("Atenção", "Attention"))
            VStack(alignment: .leading, spacing: 1) {
                Text(problem).nText(.body, NTheme.warning)
                CaptionText(L("Enquanto isso, os arquivos ficam neste Mac", "Meanwhile, files stay on this Mac"))
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: NTheme.Space.s)
            NButton(L("Usar este Mac", "Use this Mac"), size: .small) { storage.use(nil) }
        }
        .frame(minHeight: NTheme.Space.row)
    }

    private var captures: some View {
        VStack(alignment: .leading, spacing: 0) {
            NToggle(SettingID.captureFiles.title, isOn: $model.capturesInGeneralFolder)
            if let own = model.settings.settings.capture.folder {
                FolderLine(url: own, root: nil, onChoose: { model.chooseFolder(for: .captures) }, onReveal: { model.services.system.revealInFinder($0) })
                    .transition(.opacity)
            }
        }
        .settingsLine()
        .nAnimation(.control, value: model.settings.settings.capture.folder)
    }

    @ViewBuilder
    private func notes(_ keepsNotes: Binding<Bool>) -> some View {
        if let own = model.settings.settings.notes.mirrorFolder {
            // They already go somewhere else, so there is nothing to turn on here.
            SettingsRow(SettingID.noteFiles.title) {
                LinkButton(FolderText.crumbs(own, from: nil).last ?? "", isExternal: false) { model.open(.notes) }
            }
        } else {
            NToggle(SettingID.noteFiles.title, isOn: keepsNotes).settingsLine()
        }
    }
}

/// Every place there is, by its mark. The ones that are not on this Mac are dim and lead to their page.
private struct StoragePlaces: View {
    let storage: StorageModel
    let onChoose: @MainActor (StorageLocation) -> Void
    @Namespace private var namespace

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: NTheme.Space.xs, alignment: .top), count: 6)

    var body: some View {
        let chosen = storage.chosen?.id
        LazyVGrid(columns: Self.columns, alignment: .leading, spacing: NTheme.Space.s) {
            ForEach(Array(storage.places.enumerated()), id: \.element.id) { index, place in
                PlaceTile(place: place, isChosen: place.id == chosen, namespace: namespace) { onChoose(place) }
                    .staggeredAppear(index: index)
            }
        }
        // As tall as one row of places, so nothing jumps when they arrive.
        .frame(minHeight: 96, alignment: .top)
        .nAnimation(.control, value: chosen)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(SettingID.place.title)
    }
}

private struct PlaceTile: View {
    let place: StorageLocation
    let isChosen: Bool
    let namespace: Namespace.ID
    let action: @MainActor () -> Void

    var body: some View {
        SurfaceButton(isSelected: isChosen, radius: NTheme.Radius.card, action: action) { isHovered in
            VStack(spacing: NTheme.Space.xs) {
                mark
                    .opacity(place.isInstalled || isHovered ? 1 : 0.42)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background { surface(isHovered) }
                Text(place.name)
                    .nText(isChosen ? .captionStrong : .caption, isChosen || isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                if let second {
                    Text(second).nText(.caption, NTheme.textSecondary).lineLimit(1).truncationMode(.middle)
                }
            }
        }
        .accessibilityLabel([place.name, place.account].compactMap(\.self).joined(separator: ", "))
        .accessibilityValue(place.isInstalled ? "" : L("não instalado", "not installed"))
        .accessibilityHint(place.isInstalled ? "" : L("Abre a página para instalar", "Opens the page to install it"))
    }

    private var second: String? { place.isInstalled ? place.account : L("instalar", "install") }

    @ViewBuilder private var mark: some View {
        if let service = place.service {
            ServiceIcon(id: service, name: place.name, size: 28)
        } else {
            Image(systemName: "laptopcomputer").font(NTheme.Fonts.symbol(24, weight: .light)).foregroundStyle(NTheme.textPrimary)
        }
    }

    @ViewBuilder
    private func surface(_ isHovered: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous)
        if isChosen {
            shape.fill(NTheme.surfaceActive)
                .overlay { shape.strokeBorder(NTheme.textPrimary.opacity(0.44), lineWidth: 1) }
                .matchedGeometryEffect(id: "chosen", in: namespace)
        } else if isHovered {
            shape.fill(NTheme.surface)
        }
    }
}

/// Offers, once, to bring what is already in the old folder.
private struct MoveOffer: View {
    let offer: StorageModel.Offer
    let onMove: @MainActor () -> Void
    let onDismiss: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: NTheme.Space.xs) {
                Text(offer.isMoving ? L("Levando os arquivos", "Moving the files") : L("Levar o que já existe?", "Move your existing files here?"))
                    .nText(.body, NTheme.textPrimary)
                    .contentTransition(.opacity)
                    .nShimmer(offer.isMoving)
                Spacer(minLength: NTheme.Space.s)
                if !offer.isMoving {
                    NButton(L("Deixar lá", "Leave them"), kind: .ghost, size: .small, action: onDismiss)
                    NButton(L("Levar", "Move"), kind: .primary, size: .small, action: onMove)
                }
            }
            .frame(minHeight: NTheme.Space.row)
            if let problem = offer.problem { ProblemText(problem) }
        }
    }
}
