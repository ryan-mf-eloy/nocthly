import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What the words in the field can become: a question, something that exists, or a new note.
struct ResultList: View {
    let model: HomeModel
    let onFailure: @MainActor (any Error) -> Void
    @Environment(\.nHasKeyboard) private var hasKeyboard

    var body: some View {
        let words = HomeSearch.words(in: model.question), now = HomeTime(now: model.now())
        VStack(spacing: 0) {
            if model.hasAI != false {
                NRow(askTitle, isSelected: isSelected(.ask), action: { perform(.ask) }) {
                    answerer.frame(width: 20)
                } trailing: {
                    if hasKeyboard { NShortcutHint("↵") }
                }
            }
            ForEach(model.results) { result in
                ResultRow(result: result, words: words, time: now, model: model, isSelected: isSelected(.open(result.id))) {
                    perform(.open(result.id))
                }
                .transition(.opacity)
            }
            if model.hasAI != false || !model.results.isEmpty { NDivider().padding(.vertical, NTheme.Space.xs) }
            NRow(L("Nova nota", "New note"), isSelected: isSelected(.note), action: { perform(.note) }) {
                Image(systemName: "square.and.pencil").font(NTheme.Fonts.symbol(13)).foregroundStyle(NTheme.textSecondary).frame(width: 20)
                    .accessibilityHidden(true)
            } trailing: {
                if hasKeyboard { NShortcutHint("⌥↵") }
            }
        }
        .nAnimation(.control, value: model.results)
    }

    private var askTitle: String {
        guard let answerer = model.answerer, answerer != .appleOnDevice else { return L("Perguntar", "Ask") }
        return L("Perguntar ao \(answerer.makerName)", "Ask \(answerer.makerName)")
    }

    @ViewBuilder private var answerer: some View {
        if let answerer = model.answerer {
            ServiceIcon(id: answerer.makerMark, name: answerer.makerName, size: 16).transition(.opacity)
        } else {
            NocthlyFace(isActive: false).frame(height: 13)
        }
    }

    /// Without the keyboard, Return answers to another app.
    private func isSelected(_ choice: HomeModel.Choice) -> Bool { hasKeyboard && model.choice == choice }

    private func perform(_ choice: HomeModel.Choice) {
        Task { do { try await model.perform(choice) } catch { onFailure(error) } }
    }
}

private struct ResultRow: View {
    let result: HomeResult
    let words: [String]
    let time: HomeTime
    let model: HomeModel
    let isSelected: Bool
    let action: @MainActor () -> Void

    var body: some View {
        let age = time.age(of: result.item.date), project = model.project(of: result.item)
        NRow(attributed: title, subtitle: result.excerpt, isInline: true, isSelected: isSelected, action: action) {
            RecentMark(kind: result.item.kind).frame(width: 20)
        } trailing: {
            HStack(spacing: NTheme.Space.s) {
                if let project { NProjectDot(project) }
                Text(age)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel([result.item.kindName, result.item.title, result.excerpt, project?.name, age].compactMap(\.self).joined(separator: ", "))
    }

    private var title: AttributedString {
        let text = result.item.title
        var strong = AttributeContainer()
        strong[AttributeScopes.SwiftUIAttributes.FontAttribute.self] = NTypeface.font(NTextStyle.body.size, .semibold)
        var title = AttributedString(), position = text.startIndex
        for range in HomeSearch.ranges(of: words, in: text) {
            title += AttributedString(String(text[position..<range.lowerBound]))
            title += AttributedString(String(text[range]), attributes: strong)
            position = range.upperBound
        }
        return title + AttributedString(String(text[position...]))
    }
}
