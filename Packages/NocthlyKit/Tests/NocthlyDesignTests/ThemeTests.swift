import AppKit
import Foundation
import Testing
@testable import NocthlyDesign

struct ColorValueTests {
    @Test func readsEveryHexForm() throws {
        let accent = NColorValue(red: 0x8B / 255, green: 0x7C / 255, blue: 1)
        #expect(NColorValue(hex: "#8B7CFF") == accent)
        #expect(NColorValue(hex: "8b7cff") == accent)
        #expect(NColorValue(hex: " #8B7CFF\n") == accent)
        #expect(NColorValue(hex: "#fff") == NColorValue(white: 1))
        #expect(NColorValue(hex: "#f00") == NColorValue(red: 1, green: 0, blue: 0))
        let translucent = try #require(NColorValue(hex: "#00000080"))
        #expect(abs(translucent.opacity - 128 / 255) < 0.0001)
    }

    @Test(arguments: ["", "#", "#12", "#12345", "#1234567", "#GG0000", "red", "#+12345", "#１２３"])
    func rejectsWhatIsNotAColor(_ text: String) {
        #expect(NColorValue(hex: text) == nil)
    }

    @Test func increasedContrastIsEnoughOnThePanel() {
        let panel = NTheme.Palette.panel
        for (usual, increased) in [
            (NTheme.Palette.textSecondary, NTheme.IncreasedContrast.textSecondary),
            (NTheme.Palette.textTertiary, NTheme.IncreasedContrast.textTertiary),
        ] {
            #expect(increased.over(panel).contrast(on: panel) >= 7)
            #expect(increased.opacity > usual.opacity)
        }
        #expect(NTheme.IncreasedContrast.line.over(panel).contrast(on: panel) >= 3)
    }

    @Test func onlyMoreContrastTakesTheStrongerColor() {
        let usual = NColorValue(white: 1, opacity: 0.25), increased = NColorValue(white: 1, opacity: 0.75)
        #expect(usual.shown(increased: increased, in: .accessibilityHighContrastDarkAqua) == increased)
        #expect(usual.shown(increased: increased, in: .darkAqua) == usual)
        #expect(usual.shown(increased: increased, in: nil) == usual)
    }

    #if os(macOS)
    @Test func followsTheContrastOfTheAppearance() throws {
        let usual = NColorValue(white: 1, opacity: 0.25), increased = NColorValue(white: 1, opacity: 0.75)
        let color = usual.platformColor(increased: increased)
        for name in [NSAppearance.Name.darkAqua, .accessibilityHighContrastDarkAqua] {
            let appearance = try #require(NSAppearance(named: name))
            // Asked for by name, the high contrast one is an ordinary dark one until the person turns the option on.
            let opacity = usual.shown(increased: increased, in: appearance.bestMatch(from: [.darkAqua, .accessibilityHighContrastDarkAqua])).opacity
            var found: CGFloat?
            appearance.performAsCurrentDrawingAppearance { found = color.usingColorSpace(.sRGB)?.alphaComponent }
            #expect(abs((found ?? 0) - opacity) < 0.01)
        }
    }
    #endif

    @Test func contrastMatchesTheStandard() {
        let black = NColorValue(white: 0)
        #expect(abs(NColorValue(white: 1).contrast(on: black) - 21) < 0.001)
        #expect(abs(black.contrast(on: black) - 1) < 0.001)
        // #767676 on white is the well-known 4.54:1.
        #expect(abs((NColorValue(hex: "#767676") ?? black).contrast(on: NColorValue(white: 1)) - 4.54) < 0.01)
    }

    @Test(arguments: ["#000000", "#1A1A66", "#400000", "#7C7CFF", "#FFFFFF"])
    func outsideColorsBecomeReadable(_ hex: String) throws {
        let background = NColorValue(white: 0.13)
        let color = try #require(NColorValue(hex: hex)).readable(on: background)
        #expect(color.contrast(on: background) >= 4.5)
    }

    @Test func aReadableColorIsKept() throws {
        let color = try #require(NColorValue(hex: "#34D399"))
        #expect(color.readable() == color)
    }
}

struct ThemeContrastTests {
    typealias Palette = NTheme.Palette

    /// Where text is drawn: the panel, a card on it, and a selected row on the card.
    static let backgrounds: [NColorValue] = {
        let card = Palette.surface.over(Palette.panel)
        return [Palette.panel, card, Palette.surfaceActive.over(card)]
    }()

    @Test(arguments: [
        Palette.textPrimary, Palette.textSecondary, Palette.accentText, Palette.success, Palette.warning, Palette.danger,
    ])
    func textIsReadable(_ color: NColorValue) {
        for background in Self.backgrounds { #expect(color.contrast(on: background) >= 4.5) }
    }

    @Test func accentIsVisibleOnEverySurface() {
        for background in Self.backgrounds { #expect(Palette.accent.contrast(on: background) >= 3) }
    }

    /// Titles stay readable at the default gradient, even over a white window and at the bottom edge.
    @Test func primaryTextSurvivesTheGradient() {
        let veil = NColorValue(white: 0, opacity: BackgroundVeil.finalOpacity(0.5)).over(NColorValue(white: 1))
        #expect(Palette.textPrimary.contrast(on: veil) >= 4.5)
    }

    @Test func hierarchyGetsFainter() {
        let contrasts = [Palette.textPrimary, Palette.textSecondary, Palette.textTertiary].map { $0.contrast(on: Palette.panel) }
        #expect(contrasts == contrasts.sorted(by: >))
        #expect(contrasts[2] >= 3)
    }
}

struct BackgroundVeilTests {
    @Test func followsTheTranslucencySetting() {
        #expect(BackgroundVeil.finalOpacity(0) == 0.86)
        #expect(abs(BackgroundVeil.finalOpacity(1) - 0.40) < 0.0001)
        #expect(BackgroundVeil.finalOpacity(-3) == 0.86)
        #expect(BackgroundVeil.finalOpacity(9) == BackgroundVeil.finalOpacity(1))
    }

    @Test func startsOpaqueAndOnlyFades() {
        let stops = BackgroundVeil.stops(to: 0.4)
        #expect(stops.first?.opacity == 1)
        #expect(stops.first?.location == 0)
        #expect(stops.last?.location == 1)
        #expect(abs((stops.last?.opacity ?? 0) - 0.4) < 0.0001)
        #expect(stops.map(\.opacity) == stops.map(\.opacity).sorted(by: >))
        #expect(stops.map(\.location) == stops.map(\.location).sorted())
    }
}

struct MotionTests {
    @Test func listItemsArriveOneAfterAnotherUpToALimit() {
        #expect(NMotion.staggerDelay(at: 0) == 0)
        #expect(abs(NMotion.staggerDelay(at: 3) - 0.054) < 0.0001)
        #expect(NMotion.staggerDelay(at: 8) == NMotion.staggerDelay(at: 200))
        #expect(NMotion.staggerDelay(at: -1) == 0)
    }

    @Test func springsMatchTheSpec() {
        #expect(NMotion.open.response == 0.42 && NMotion.open.damping == 0.78)
        #expect(NMotion.close.response == 0.34 && NMotion.close.damping == 0.92)
        #expect(NMotion.route.response == 0.38 && NMotion.route.damping == 0.86)
        #expect(NMotion.compact.response == 0.40 && NMotion.compact.damping == 0.74)
        #expect(NMotion.reducedDuration == 0.15)
    }
}

struct FaceChoreographyTests {
    @Test func blinksAtIrregularIntervalsAndEndsAtRest() {
        var generator = SystemRandomNumberGenerator()
        var pauses: Set<TimeInterval> = []
        for _ in 0..<40 {
            let beats = FaceChoreography.beats(for: .neutral, using: &generator)
            #expect(beats.first?.pose.leftEye == 0)
            #expect(beats.last?.pose == FaceChoreography.rest(for: .neutral))
            #expect((2.4...6.4).contains(beats.first?.delay ?? 0))
            pauses.insert(beats.first?.delay ?? 0)
        }
        #expect(pauses.count > 20)
    }

    @Test(arguments: NocthlyFace.Mood.allCases)
    func neverSpinsWithoutWaiting(_ mood: NocthlyFace.Mood) {
        var generator = SystemRandomNumberGenerator()
        let beats = FaceChoreography.beats(for: mood, using: &generator)
        let isStill = mood == .error || mood == .sleeping
        #expect(beats.isEmpty == isStill)
        if !isStill { #expect(beats.map(\.delay).reduce(0, +) > 0.5) }
    }
}
