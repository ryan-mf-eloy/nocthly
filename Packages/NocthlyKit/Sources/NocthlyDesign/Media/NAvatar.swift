import NocthlyCore
import SwiftUI

/// A person, or a service without a mark, as initials on a soft colour that is always the same for the same name.
public struct NAvatar: View {
    private let initials: String
    private let color: Color
    private let side: CGFloat
    private let name: String?

    /// - Parameters:
    ///   - isMe: the person who uses the app is white.
    ///   - colors: the colours of the people this one is seen with. Without it, the name alone decides.
    public init(name: String, side: CGFloat = 22, isMe: Bool = false, colors: PeopleColors? = nil) {
        initials = Self.initials(of: name)
        color = isMe ? .white : (colors?[name] ?? ServiceStyle.color(for: name)).color
        self.side = side
        self.name = name
    }

    init(initials: String, color: Color, side: CGFloat) {
        self.initials = initials
        self.color = color
        self.side = side
        name = nil
    }

    public var body: some View {
        Text(initials)
            .font(NTypeface.font(side * (initials.count > 1 ? 0.4 : 0.46), .semibold))
            .foregroundStyle(NTheme.textOnLight)
            .lineLimit(1)
            .fixedSize()
            .frame(width: side, height: side)
            .background(color, in: Circle())
            .accessibilityElement()
            .accessibilityLabel(name ?? initials)
            .accessibilityHidden(name == nil)
    }

    /// First letters of the first and the last name: "Marina Alves Costa" is "MC". An address is who comes before the @.
    nonisolated static func initials(of name: String) -> String {
        let words = name.prefix { $0 != "@" }.split { !$0.isLetter && !$0.isNumber }
        let picked = words.count > 1 ? [words.first, words.last] : [words.first]
        let letters = picked.compactMap { $0?.first }.map { String($0).uppercased() }.joined()
        return letters.isEmpty ? "?" : letters
    }
}

/// Who has which colour among people seen together. Each keeps the colour of the name, unless somebody before already
/// has it, so two people only share one when there are more people than colours.
public nonisolated struct PeopleColors: Hashable, Sendable {
    private var indices: [String: Int] = [:]

    /// - Parameter names: in the order they came, so that whoever arrives later changes nobody's colour.
    public init(_ names: [String]) {
        let count = ServiceStyle.palette.count
        for name in names where indices[name.lowercased()] == nil {
            let own = ServiceStyle.colorIndex(for: name)
            let taken = Set(indices.values)
            indices[name.lowercased()] = (0..<count).lazy.map { (own + $0) % count }.first { !taken.contains($0) } ?? own
        }
    }

    subscript(name: String) -> NColorValue? { indices[name.lowercased()].map(ServiceStyle.color(at:)) }
}

/// People side by side, each a little behind the one before, and how many more there are.
public struct NAvatarStack: View {
    private let names: [String]
    private let colors: PeopleColors
    private let side: CGFloat
    private let limit: Int

    public init(_ names: [String], side: CGFloat = 22, limit: Int = 4) {
        self.names = names
        colors = PeopleColors(names)
        self.side = side
        self.limit = limit
    }

    public var body: some View {
        HStack(spacing: -overlap) {
            ForEach(Array(names.prefix(shown).enumerated()), id: \.offset) { index, name in
                NAvatar(name: name, side: side, colors: colors)
                    // A gap in the colour of the panel, cut out of the next one.
                    .overlay { Circle().stroke(NTheme.panel, lineWidth: 1.5).padding(-0.75) }
                    .zIndex(Double(names.count - index))
            }
            if names.count > shown {
                Text("+\(names.count - shown)")
                    .nText(.caption, NTheme.textSecondary)
                    .padding(.leading, overlap + NTheme.Space.xs)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(names.formatted(.list(type: .and).locale(AppLanguage.current.locale)))
    }

    /// Only the edge of the colour: with the gap, any more would hide part of the initials.
    private var overlap: CGFloat { side * 0.12 }
    private var shown: Int { names.count > limit + 1 ? limit : names.count }
}
