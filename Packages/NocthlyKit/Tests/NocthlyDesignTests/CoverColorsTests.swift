import Foundation
@testable import NocthlyDesign
import Testing

@Suite struct CoverColorsTests {
    private typealias Pixel = (UInt8, UInt8, UInt8)

    /// A small picture, each colour as many times as asked.
    private static func pixels(_ parts: [(Pixel, Int)]) -> [UInt8] {
        parts.flatMap { color, count in Array(repeating: [color.0, color.1, color.2, 255], count: count).flatMap(\.self) }
    }

    private static func hue(_ color: NColorValue) -> Double { PerceivedColor(red: color.red, green: color.green, blue: color.blue).hue }
    private static func chroma(_ color: NColorValue) -> Double { PerceivedColor(red: color.red, green: color.green, blue: color.blue).chroma }
    private static func gap(_ one: NColorValue, _ other: NColorValue) -> Double { PerceivedColor.gap(hue(one), hue(other)) }

    private static let covers: [[UInt8]] = [
        pixels([((214, 40, 57), 900), ((250, 240, 230), 700)]),
        pixels([((255, 221, 0), 1500), ((20, 20, 20), 100)]),
        pixels([((0, 255, 80), 1600)]),
        pixels([((0, 200, 255), 800), ((255, 120, 200), 800)]),
        pixels([((40, 30, 90), 800), ((240, 150, 90), 500), ((120, 200, 160), 300)]),
        pixels([((128, 128, 128), 1600)]),
        pixels([((255, 255, 255), 1600)]),
        pixels([((0, 0, 0), 1600)]),
    ]

    @Test(arguments: covers.indices)
    func textIsReadableOverTheColours(index: Int) {
        let colors = CoverColors(pixels: Self.covers[index])
        for color in [colors.first, colors.second, colors.third] {
            let behind = color.withOpacity(CoverColors.strength).over(NTheme.Palette.panel)
            #expect(NTheme.Palette.textPrimary.contrast(on: behind) >= 7)
            #expect(NTheme.Palette.textSecondary.contrast(on: behind) >= 4.5)
            // The bars and the buttons that are on.
            #expect(colors.mark.contrast(on: behind) >= 4.5)
        }
        #expect(colors.mark.contrast(on: NTheme.Palette.panel) >= 7)
    }

    @Test func theHueOfTheCoverStays() {
        let red = CoverColors(pixels: Self.covers[0])
        let original = NColorValue(red: 214 / 255, green: 40 / 255, blue: 57 / 255)
        #expect(Self.gap(red.first, original) < 0.2)
        #expect(Self.gap(red.mark, original) < 0.2)
        #expect(Self.chroma(red.first) > 0.08)
    }

    @Test func twoColoursOfTheCoverAreBothThere() {
        let colors = CoverColors(pixels: Self.covers[3])
        let blue = NColorValue(red: 0, green: 200 / 255, blue: 1), pink = NColorValue(red: 1, green: 120 / 255, blue: 200 / 255)
        let found = [colors.first, colors.second]
        #expect(found.contains { Self.gap($0, blue) < 0.3 })
        #expect(found.contains { Self.gap($0, pink) < 0.3 })
    }

    @Test func nothingIsLouderThanTheEyeLikes() {
        for color in [CoverColors(pixels: Self.covers[2]), CoverColors(pixels: Self.covers[1])].flatMap({ [$0.first, $0.second, $0.third] }) {
            #expect(Self.chroma(color) < 0.16)
        }
    }

    /// Dark yellow is olive, and nobody would say it came from the cover.
    @Test func yellowGoesToAmberAndNotToGreen() {
        let colors = CoverColors(pixels: Self.covers[1])
        #expect(colors.first.red > colors.first.green)
    }

    @Test(arguments: [5, 6, 7])
    func aCoverWithoutColourStaysGrey(index: Int) {
        let colors = CoverColors(pixels: Self.covers[index])
        for color in [colors.first, colors.second, colors.third, colors.mark] { #expect(Self.chroma(color) < 0.01) }
        // And is still a light, not a hole.
        #expect(colors.first.luminance > 0.02)
    }

    @Test func aSmallLogoOnBlackGivesItsColour() {
        let colors = CoverColors(pixels: Self.pixels([((6, 6, 8), 1560), ((230, 30, 30), 40)]))
        #expect(colors.first.red > colors.first.green * 2)
    }

    @Test func aFewStrayPixelsDoNot() {
        let colors = CoverColors(pixels: Self.pixels([((90, 90, 90), 1598), ((230, 30, 30), 2)]))
        #expect(Self.chroma(colors.first) < 0.01)
    }

    @Test func whatIsTransparentDoesNotCount() {
        var pixels = Self.pixels([((0, 90, 255), 200)])
        pixels += Array(repeating: [255, 0, 0, 0] as [UInt8], count: 1400).flatMap(\.self)
        let colors = CoverColors(pixels: pixels)
        #expect(colors.first.blue > colors.first.red)
    }

    @Test func aPictureWithoutPixelsHasAFallback() {
        #expect(CoverColors(pixels: []) == CoverColors(pixels: Self.pixels([((0, 0, 0), 10)])))
    }

    @Test func aTintGivesThreeNeighbours() {
        let colors = CoverColors(tint: NTheme.Palette.accent)
        #expect(Self.gap(colors.first, NTheme.Palette.accent) < 0.2)
        #expect(Set([colors.first, colors.second, colors.third]).count == 3)
        #expect(Self.gap(colors.first, colors.second) < 0.6)
    }
}
