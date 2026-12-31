import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The sign of a project on a disc of its own colour, where the project is what the line is about.
struct ProjectSign: View {
    let project: Project
    var side: CGFloat = 28

    var body: some View {
        NProjectMark(project, size: (side * 0.46).rounded())
            .frame(width: side, height: side)
            .background(NProject.color(project).opacity(0.16), in: Circle())
    }
}

/// How much of each kind there is, as small as it can be.
struct GlanceMarks: View {
    let glance: ProjectGlance

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ProjectKind.allCases, id: \.self) { kind in
                HStack(spacing: 5) {
                    Image(systemName: kind.symbol).font(NTheme.Fonts.symbol(11)).foregroundStyle(NTheme.textTertiary)
                    Text("\(glance[kind])").font(NTheme.Fonts.number(11.5, weight: .regular)).foregroundStyle(NTheme.textSecondary)
                        .contentTransition(.numericText())
                        .frame(minWidth: 15, alignment: .trailing)
                }
                // Each kind has its place, so the lines of the list can be compared.
                .frame(width: 46, alignment: .trailing)
                .opacity(glance[kind] == 0 ? 0 : 1)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(glance.words.isEmpty ? L("Vazio", "Empty") : glance.words)
    }
}

/// A clickable area that draws itself.
struct PlainButton<Label: View>: View {
    @FocusState private var isFocused: Bool
    @State private var isHovered = false
    var cornerRadius = NTheme.Radius.small
    let action: @MainActor () -> Void
    /// Receives true while the pointer is over it.
    @ViewBuilder let label: (Bool) -> Label

    var body: some View {
        Button(action: action) { label(isHovered) }
            .buttonStyle(PlainButtonLook())
            .focused($isFocused)
            .focusEffectDisabled()
            .onHover { isHovered = $0 }
            .focusRing(isFocused, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .animation(NMotion.hover, value: isHovered)
    }
}

private struct PlainButtonLook: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.65 : 1)
            .animation(NMotion.hover, value: configuration.isPressed)
    }
}

/// The name of the project, written over where it stands.
struct EditableName: View {
    let name: String
    /// A picture of the field, empty, which otherwise takes a click.
    var showsField = false
    let onCommit: @MainActor (String) -> Void
    @State private var draft = ""
    @State private var isEditing = false
    @FocusState private var isFocused: Bool
    @Environment(\.nReturnKeyboard) private var returnKeyboard

    var body: some View {
        ZStack(alignment: .leading) {
            if isEditing || showsField { field } else { text }
        }
        .frame(minHeight: NTheme.minimumTarget)
        // The click that starts the editing is also the one that asks for the keyboard.
        .keyboardZone()
    }

    private var field: some View {
        NLineField(L("Nome do projeto", "Project name"), text: $draft, focus: $isFocused)
            .nText(.heading, NTheme.textPrimary)
            .onSubmit {
                commit()
                returnKeyboard()
            }
            .onKeyPress(.escape) {
                isEditing = false
                returnKeyboard()
                return .handled
            }
            .suppressesSystemMenu()
            .task { isFocused = true }
            .onChange(of: isFocused) { _, focused in if !focused { commit() } }
            // The panel can close before the field gives up the focus.
            .onDisappear(perform: commit)
    }

    private var text: some View {
        PlainButton(action: begin) { isHovered in
            HStack(spacing: 6) {
                Text(name).nText(.heading, NTheme.textPrimary).lineLimit(1).truncationMode(.tail).contentTransition(.opacity)
                Image(systemName: "pencil").font(NTheme.Fonts.symbol(11)).foregroundStyle(NTheme.textSecondary)
                    .opacity(isHovered ? 1 : 0)
            }
            .frame(minHeight: NTheme.minimumTarget)
        }
        .nTooltip(name)
        .accessibilityLabel(name)
        .accessibilityHint(L("Edita o nome", "Edits the name"))
        .accessibilityAddTraits(.isHeader)
    }

    private func begin() {
        draft = name
        isEditing = true
    }

    private func commit() {
        guard isEditing else { return }
        isEditing = false
        onCommit(draft)
    }
}

/// Reading takes a moment nobody sees. The spinner is only for when it takes longer.
struct LateSpinner: View {
    @State private var isShown = false

    var body: some View {
        ZStack { if isShown { NSpinner(size: 16, color: NTheme.textSecondary).transition(.opacity) } }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .nAnimation(.control, value: isShown)
            .task {
                try? await Task.sleep(for: .milliseconds(300))
                isShown = !Task.isCancelled
            }
    }
}
