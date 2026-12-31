import NocthlyCore
import SwiftUI

/// A file, by its kind: a small sheet with what one finds in it.
public struct NFileIcon: View {
    private let kind: FileAttachment.Kind
    private let height: CGFloat

    /// - Parameter kind: said by the name beside it, so VoiceOver skips the drawing.
    public init(_ kind: FileAttachment.Kind, height: CGFloat = 28) {
        self.kind = kind
        self.height = height
    }

    public var body: some View {
        let tint = kind.tint.color, sheet = SheetShape()
        ZStack {
            sheet.fill(tint.opacity(0.16))
            sheet.stroke(tint.opacity(0.55), lineWidth: 1)
            SheetFold().fill(tint.opacity(0.55))
            Image(systemName: kind.symbol)
                .font(NTheme.Fonts.symbol(height * 0.34, weight: .semibold))
                .foregroundStyle(tint)
                .offset(y: height * 0.12)
        }
        .frame(width: height * 0.8, height: height)
        .accessibilityHidden(true)
    }
}

private extension FileAttachment.Kind {
    var symbol: String {
        switch self {
        case .document: "text.alignleft"
        case .sheet: "tablecells"
        case .slides: "chart.bar.fill"
        case .text: "curlybraces"
        case .image: "photo"
        case .audio: "waveform"
        case .video: "play.fill"
        }
    }

    var tint: NColorValue {
        switch self {
        case .document: NColorValue(red: 0.56, green: 0.75, blue: 1)
        case .sheet: NTheme.Palette.success
        case .slides: NColorValue(red: 1, green: 0.66, blue: 0.42)
        case .text: NColorValue(white: 0.82)
        case .image: NColorValue(red: 0.45, green: 0.85, blue: 0.9)
        case .audio: NTheme.Palette.accentText
        case .video: NColorValue(red: 1, green: 0.58, blue: 0.72)
        }
    }
}

/// A sheet of paper with a corner turned down.
private nonisolated struct SheetShape: Shape {
    static let fold = 0.32

    func path(in rect: CGRect) -> Path {
        let fold = rect.width * Self.fold, radius = rect.width * 0.16
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - fold, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + fold))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: radius)
        path.closeSubpath()
        return path
    }
}

private nonisolated struct SheetFold: Shape {
    func path(in rect: CGRect) -> Path {
        let fold = rect.width * SheetShape.fold
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX - fold, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - fold, y: rect.minY + fold))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + fold))
        path.closeSubpath()
        return path
    }
}

/// A file somebody gave: what it is, how much of it, and what is happening to it.
public struct NFileChip: View {
    public enum Status: Hashable {
        case still
        /// On its way or being read; the detail says which.
        case busy
        /// It is of no use here, and the detail says why.
        case problem
    }

    private let name: String
    private let kind: FileAttachment.Kind
    private let detail: String
    private let status: Status
    private let onOpen: (@MainActor () -> Void)?
    private let onRemove: (@MainActor () -> Void)?
    @State private var isHovered = false
    @Environment(\.nForcedState) private var forced

    /// - Parameters:
    ///   - detail: its size or length, what is happening, or what went wrong.
    ///   - onOpen: a click on it. Without it, it is only there to be seen.
    ///   - onRemove: takes it away, with the button on the corner.
    public init(
        _ name: String, kind: FileAttachment.Kind, detail: String, status: Status = .still,
        onOpen: (@MainActor () -> Void)? = nil, onRemove: (@MainActor () -> Void)? = nil
    ) {
        self.name = name
        self.kind = kind
        self.detail = detail
        self.status = status
        self.onOpen = onOpen
        self.onRemove = onRemove
    }

    public var body: some View {
        let isLit = forced?.isHovered ?? isHovered
        Group {
            if let onOpen {
                Button(action: onOpen) { content.background(isLit ? NTheme.surfaceActive : NTheme.surface, in: shape) }.buttonStyle(.plain)
            } else {
                content.background(NTheme.surface, in: shape)
            }
        }
        .overlay(alignment: .topTrailing) {
            if let onRemove { NCornerRemove(label: L("Remover \(name)", "Remove \(name)"), isLit: isLit, action: onRemove) }
        }
        .onHover { isHovered = $0 }
        .animation(NMotion.hover, value: isLit)
        .nAnimation(.control, value: detail)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(name), \(detail)")
    }

    private var content: some View {
        FitWidth(maximum: status == .problem ? 320 : 220) {
            HStack(spacing: 9) {
                NFileIcon(kind).saturation(status == .problem ? 0 : 1).opacity(status == .still ? 1 : 0.6)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).nText(.label, NTheme.textPrimary).lineLimit(1).truncationMode(.middle)
                    if !detail.isEmpty {
                        Text(detail).nText(.caption, status == .problem ? NTheme.warning : NTheme.textSecondary).lineLimit(1)
                            .nShimmer(status == .busy)
                            .contentTransition(.opacity)
                    }
                }
            }
            .padding(.leading, NTheme.Space.s)
            // The name ends before the button of the corner.
            .padding(.trailing, onRemove == nil ? NTheme.Space.m : NTheme.Space.l)
            .frame(height: 44)
        }
        .contentShape(shape)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }
}

/// Takes a picture or a file away, from its corner.
public struct NCornerRemove: View {
    private let label: String
    private let isLit: Bool
    private let action: @MainActor () -> Void

    /// - Parameter isLit: the pointer is over what it belongs to.
    public init(label: String, isLit: Bool, action: @escaping @MainActor () -> Void) {
        self.label = label
        self.isLit = isLit
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(NTheme.Fonts.symbol(8, weight: .bold))
                .foregroundStyle(NTheme.textOnLight)
                .frame(width: 16, height: 16)
                .background(NTheme.textPrimary, in: Circle())
                // Larger than it looks, so it is easy to hit.
                .padding(6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isLit ? 1 : 0.8)
        .offset(x: 8, y: -8)
        .accessibilityLabel(label)
    }
}
