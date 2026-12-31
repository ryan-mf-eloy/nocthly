import CoreGraphics
import Foundation
import NocthlyCore
import Testing
@testable import NocthlyCapture

struct AnnotationRendererTests {
    private let width = 240
    private let height = 160

    private func whiteRenderer() throws -> AnnotationRenderer {
        AnnotationRenderer(base: CapturedImage(image: try Pixels.solid(width: width, height: height, .white), scale: 2))
    }

    /// Red at the top left, green top right, blue bottom left, black bottom right.
    private func quadrants() throws -> AnnotationRenderer {
        let image = try Pixels.image(width: width, height: height) { x, y in
            y < 80 ? (x < 120 ? .red : .green) : (x < 120 ? .blue : .black)
        }
        return AnnotationRenderer(base: CapturedImage(image: image))
    }

    private func render(_ renderer: AnnotationRenderer, _ shape: Annotation.Shape, _ style: AnnotationStyle = AnnotationStyle()) throws -> Pixels {
        var document = renderer.newDocument()
        document.add(Annotation(shape: shape, style: style))
        return try Pixels(renderer.image(for: document).image)
    }

    @Test func anEmptyDocumentGivesTheOriginalBack() throws {
        let renderer = try quadrants()
        let result = try renderer.image(for: renderer.newDocument())
        let pixels = try Pixels(result.image)
        #expect(result.pixelSize == PixelSize(width: width, height: height))
        #expect(pixels.isClose(to: .red, x: 10, y: 10))
        #expect(pixels.isClose(to: .green, x: 230, y: 10))
        #expect(pixels.isClose(to: .blue, x: 10, y: 150))
        #expect(pixels.isClose(to: .black, x: 230, y: 150))
    }

    @Test func cropKeepsTheRightPart() throws {
        let renderer = try quadrants()
        var document = renderer.newDocument()
        document.setCrop(CGRect(x: 100, y: 60, width: 50, height: 30))
        let result = try renderer.image(for: document)
        let pixels = try Pixels(result.image)
        #expect(result.pixelSize == PixelSize(width: 50, height: 30))
        #expect(pixels.isClose(to: .red, x: 5, y: 5))
        #expect(pixels.isClose(to: .green, x: 45, y: 5))
        #expect(pixels.isClose(to: .blue, x: 5, y: 25))
        #expect(pixels.isClose(to: .black, x: 45, y: 25))
    }

    @Test func rectangleIsAnOutlineOrFilled() throws {
        let rect = CGRect(x: 40, y: 20, width: 100, height: 60)
        let outline = try render(whiteRenderer(), .rectangle(rect), AnnotationStyle(color: .blue, lineWidth: 6))
        #expect(outline.isClose(to: .blue, x: 90, y: 20))
        #expect(outline.isClose(to: .blue, x: 40, y: 50))
        #expect(outline.isClose(to: .white, x: 90, y: 50))
        #expect(outline.isClose(to: .white, x: 90, y: 110))
        let filled = try render(whiteRenderer(), .rectangle(rect), AnnotationStyle(color: .blue, isFilled: true))
        #expect(filled.isClose(to: .blue, x: 90, y: 50))
    }

    @Test func ellipseLineAndArrow() throws {
        let ellipse = try render(whiteRenderer(), .ellipse(CGRect(x: 20, y: 20, width: 200, height: 100)), AnnotationStyle(color: .green, lineWidth: 6))
        #expect(ellipse.isClose(to: .green, x: 120, y: 20))
        #expect(ellipse.isClose(to: .white, x: 24, y: 24))
        #expect(ellipse.isClose(to: .white, x: 120, y: 70))

        let line = try render(whiteRenderer(), .line(start: CGPoint(x: 20, y: 20), end: CGPoint(x: 120, y: 120)), AnnotationStyle(color: .red, lineWidth: 8))
        #expect(line.isClose(to: .red, x: 70, y: 70))
        #expect(line.isClose(to: .white, x: 120, y: 20))

        // The head is at the end: wide there, thin at the start.
        let arrow = try render(whiteRenderer(), .arrow(start: CGPoint(x: 20, y: 80), end: CGPoint(x: 200, y: 80)), AnnotationStyle(color: .red, lineWidth: 8))
        func thickness(_ x: Int) -> Int { arrow.count(in: CGRect(x: x, y: 0, width: 1, height: height)) { arrow.isClose(to: .red, x: $0, y: $1) } }
        #expect(thickness(170) > 20)
        #expect((1...10).contains(thickness(40)))
        #expect(thickness(205) == 0)
    }

    @Test func freehandDotsAndCurves() throws {
        let dot = try render(whiteRenderer(), .freehand([CGPoint(x: 50, y: 50)]), AnnotationStyle(color: .red, lineWidth: 12))
        #expect(dot.isClose(to: .red, x: 50, y: 50))
        let curve = try render(
            whiteRenderer(), .freehand([CGPoint(x: 20, y: 100), CGPoint(x: 60, y: 100), CGPoint(x: 100, y: 100), CGPoint(x: 140, y: 100)]),
            AnnotationStyle(color: .red, lineWidth: 8)
        )
        #expect(curve.isClose(to: .red, x: 22, y: 100))
        #expect(curve.isClose(to: .red, x: 138, y: 100))
    }

    @Test func highlighterLetsTheTextShow() throws {
        let image = try Pixels.image(width: width, height: height) { x, _ in x < 120 ? .black : .white }
        let renderer = AnnotationRenderer(base: CapturedImage(image: image))
        let result = try render(renderer, .highlighter([CGPoint(x: 20, y: 80), CGPoint(x: 220, y: 80)]), AnnotationStyle(color: .yellow, lineWidth: 6))
        #expect(result.luminance(x: 60, y: 80) < 110)
        #expect(result.luminance(x: 180, y: 80) > 180)
        #expect(result.buffer[180, 80].blue < 200)
        #expect(result.isClose(to: .white, x: 180, y: 120))
    }

    @Test func textIsUprightAndInsideItsFrame() throws {
        let renderer = try whiteRenderer()
        var document = renderer.newDocument()
        let style = AnnotationStyle(color: .black, fontSize: 60)
        // An L has its foot at the bottom, which tells upside-down text.
        let added = document.addText("L", at: CGPoint(x: 40, y: 30), style: style)
        let id = try #require(added)
        AnnotationRenderer.fitText(in: &document)
        let frame = try #require(document[id]?.bounds)
        #expect(frame.width > 10 && frame.height > 50)
        let pixels = try Pixels(renderer.image(for: document).image)
        func ink(_ area: CGRect) -> Int { pixels.count(in: area) { pixels.luminance(x: $0, y: $1) < 100 } }
        let everything = ink(CGRect(x: 0, y: 0, width: width, height: height))
        #expect(everything > 100)
        #expect(ink(frame.roundedOut.intersection(CGRect(x: 0, y: 0, width: width, height: height))) == everything)
        let rows = (0..<height).filter { row in ink(CGRect(x: 0, y: row, width: width, height: 1)) > 0 }
        let top = try #require(rows.first)
        let bottom = try #require(rows.last)
        #expect(ink(CGRect(x: 0, y: bottom - 3, width: width, height: 1)) >= ink(CGRect(x: 0, y: top + 3, width: width, height: 1)))
        // The baseline sits below the middle of the frame, with room for descenders under it.
        #expect(CGFloat(bottom) > frame.midY && CGFloat(bottom) < frame.maxY - 2)
    }

    @Test func labelsHaveABackground() throws {
        let renderer = try whiteRenderer()
        var document = renderer.newDocument()
        document.addText("Oi", at: CGPoint(x: 20, y: 20), style: AnnotationStyle(color: .blue, fontSize: 40, isFilled: true))
        AnnotationRenderer.fitText(in: &document)
        let frame = try #require(document.selected?.bounds)
        let pixels = try Pixels(renderer.image(for: document).image)
        #expect(pixels.isClose(to: .blue, x: Int(frame.midX), y: Int(frame.minY) + 3))
        #expect(pixels.count(in: frame) { pixels.isClose(to: .white, x: $0, y: $1, tolerance: 30) } > 20)
    }

    @Test func stepsShowTheirNumber() throws {
        let result = try render(whiteRenderer(), .step(number: 1, center: CGPoint(x: 100, y: 80)), AnnotationStyle(color: .red, fontSize: 40))
        #expect(result.isClose(to: .red, x: 100 - 26, y: 80))
        let circle = CGRect(x: 88, y: 60, width: 24, height: 40)
        #expect(result.count(in: circle) { result.isClose(to: .white, x: $0, y: $1, tolerance: 30) } > 20)
        #expect(result.isClose(to: .white, x: 100, y: 140))
    }

    @Test(arguments: [true, false])
    func redactedTextCannotBeRead(isBlur: Bool) throws {
        let image = try Pixels.image(width: width, height: height) { x, _ in x / 3 % 2 == 0 ? .black : .white }
        let renderer = AnnotationRenderer(base: CapturedImage(image: image))
        let area = CGRect(x: 40, y: 40, width: 160, height: 60)
        let pixels = try render(renderer, isBlur ? .blur(area) : .pixelate(area))

        func contrast(_ row: Int, _ columns: Range<Int>) -> Double {
            let values = columns.map { pixels.luminance(x: $0, y: row) }
            return (values.max() ?? 0) - (values.min() ?? 0)
        }
        #expect(contrast(20, 60..<72) > 200)
        for row in [40, 70, 99] {
            // The strokes were 3 pixels wide; nothing changes at that distance any more.
            let steps = zip(40..<197, 43..<200).map { abs(pixels.luminance(x: $0, y: row) - pixels.luminance(x: $1, y: row)) }
            #expect(steps.count { $0 > 40 } == 0)
            #expect(contrast(row, 40..<200) < 60)
        }
        // Nothing of the original shines through at the borders of the area.
        for (x, y) in [(40, 40), (199, 40), (40, 99), (199, 99)] {
            #expect(pixels.buffer[x, y].alpha == 255)
            #expect((60...200).contains(pixels.luminance(x: x, y: y)))
        }
    }

    @Test func redactionReplacesATranslucentBase() throws {
        let image = try Pixels.image(width: 120, height: 120) { x, _ in
            AnnotationColor(red: 1, green: 1, blue: 1, alpha: x / 3 % 2 == 0 ? 0.2 : 0.9)
        }
        let renderer = AnnotationRenderer(base: CapturedImage(image: image))
        let pixels = try render(renderer, .blur(CGRect(x: 0, y: 0, width: 120, height: 120)))
        let alphas = (30..<90).map { Int(pixels.buffer[$0, 60].alpha) }
        #expect((alphas.max() ?? 0) - (alphas.min() ?? 0) < 30)
    }

    @Test func laterAnnotationsAreOnTop() throws {
        let renderer = try whiteRenderer()
        var document = renderer.newDocument()
        let area = CGRect(x: 50, y: 50, width: 80, height: 60)
        let first = document.add(Annotation(shape: .rectangle(area), style: AnnotationStyle(color: .red, isFilled: true)))
        document.add(Annotation(shape: .rectangle(area), style: AnnotationStyle(color: .blue, isFilled: true)))
        #expect(try Pixels(renderer.image(for: document).image).isClose(to: .blue, x: 90, y: 80))
        document.bringToFront(first)
        #expect(try Pixels(renderer.image(for: document).image).isClose(to: .red, x: 90, y: 80))
    }

    @Test func screenAndExportMatch() throws {
        let renderer = try quadrants()
        var document = renderer.newDocument()
        document.add(Annotation(shape: .rectangle(CGRect(x: 100, y: 60, width: 40, height: 40)), style: AnnotationStyle(color: .yellow, isFilled: true)))
        let hidden = document.add(Annotation(shape: .rectangle(CGRect(x: 0, y: 0, width: 240, height: 160)), style: AnnotationStyle(color: .white, isFilled: true)))

        // Half size, displaced, y axis pointing down: what an editor view does.
        let context = try #require(CGContext.bitmap(width: 200, height: 120))
        context.translateBy(x: 0, y: 120)
        context.scaleBy(x: 1, y: -1)
        renderer.draw(document, in: context, rect: CGRect(x: 40, y: 20, width: 120, height: 80), hiding: hidden)
        let pixels = try Pixels(try #require(context.makeImage()))
        #expect(pixels.isClose(to: .red, x: 45, y: 25))
        #expect(pixels.isClose(to: .black, x: 155, y: 95))
        #expect(pixels.isClose(to: .yellow, x: 100, y: 60))
        #expect(pixels.buffer[10, 10].alpha == 0)
        #expect(pixels.buffer[180, 60].alpha == 0)
    }

    @Test func exportKeepsTheDensity() throws {
        let renderer = try whiteRenderer()
        let copy = try CapturedImage(data: try renderer.data(for: renderer.newDocument(), as: .png))
        #expect(copy.scale == 2)
        #expect(copy.pixelSize == PixelSize(width: width, height: height))
    }
}
