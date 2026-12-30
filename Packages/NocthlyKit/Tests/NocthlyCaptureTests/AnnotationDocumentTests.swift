import CoreGraphics
import Foundation
import Testing
@testable import NocthlyCapture

struct AnnotationDocumentTests {
    private var document = AnnotationDocument(baseSize: CGSize(width: 1000, height: 600))
    private let style = AnnotationStyle()

    private func rectangle(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 100, _ height: CGFloat = 60, filled: Bool = false) -> Annotation {
        Annotation(shape: .rectangle(CGRect(x: x, y: y, width: width, height: height)), style: AnnotationStyle(isFilled: filled))
    }

    private func numbers(_ document: AnnotationDocument) -> [Int] {
        document.annotations.compactMap { if case .step(let number, _) = $0.shape { number } else { nil } }
    }

    // MARK: Drawing

    @Test mutating func drawingIsOneUndoStep() throws {
        let added = document.beginDrawing(.arrow, at: CGPoint(x: 10, y: 10), style: style)
        let id = try #require(added)
        document.continueDrawing(to: CGPoint(x: 50, y: 10))
        document.continueDrawing(to: CGPoint(x: 90, y: 40))
        #expect(!document.canUndo)
        let isKept = document.endDrawing()
        #expect(isKept)
        #expect(document[id]?.shape == .arrow(start: CGPoint(x: 10, y: 10), end: CGPoint(x: 90, y: 40)))
        #expect(document.selectedID == id)
        document.undo()
        #expect(document.annotations.isEmpty)
        #expect(!document.canUndo)
        document.redo()
        #expect(document.annotations.map(\.id) == [id])
    }

    @Test mutating func aClickIsNotAShape() {
        document.beginDrawing(.rectangle, at: CGPoint(x: 10, y: 10), style: style)
        document.continueDrawing(to: CGPoint(x: 11, y: 11))
        let isKept = document.endDrawing()
        #expect(!isKept)
        #expect(document.annotations.isEmpty)
        #expect(!document.canUndo)
        #expect(document.selectedID == nil)
    }

    @Test mutating func shiftConstrains() throws {
        let squareID = document.beginDrawing(.ellipse, at: CGPoint(x: 100, y: 100), style: style)
        let square = try #require(squareID)
        document.continueDrawing(to: CGPoint(x: 60, y: 180), constrained: true)
        document.endDrawing()
        #expect(document[square]?.bounds == CGRect(x: 20, y: 100, width: 80, height: 80))

        document.beginDrawing(.line, at: .zero, style: style)
        document.continueDrawing(to: CGPoint(x: 100, y: 8), constrained: true)
        document.endDrawing()
        let line = try #require(document.selected)
        #expect(abs(line.position(of: .end).y) < 0.001)
    }

    @Test mutating func freehandCollectsPoints() throws {
        document.beginDrawing(.freehand, at: .zero, style: style)
        for x in 1...10 { document.continueDrawing(to: CGPoint(x: CGFloat(x) * 5, y: 3)) }
        document.continueDrawing(to: CGPoint(x: 50.4, y: 3))
        document.endDrawing()
        guard case .freehand(let points)? = document.selected?.shape else { Issue.record("not freehand"); return }
        #expect(points.count == 11)
    }

    @Test mutating func textIsAddedWhenTypingEnds() throws {
        #expect((document.beginDrawing(.text, at: .zero, style: style)) == nil)
        #expect((document.addText("  \n", at: .zero, style: style)) == nil)
        let added = document.addText("Olá", at: CGPoint(x: 20, y: 30), style: style)
        let id = try #require(added)
        #expect(document[id]?.bounds.origin == CGPoint(x: 20, y: 30))
        document.setText("Olá\nmundo", for: id)
        let taller = try #require(document[id]?.bounds)
        #expect(taller.height > style.fontSize * 2)
        document.setText("", for: id)
        #expect(document.annotations.isEmpty)
        document.undo()
        #expect(document[id] != nil)
    }

    @Test mutating func measuringTextIsNotAnUndoStep() throws {
        let added = document.addText("Olá", at: .zero, style: style)
        let id = try #require(added)
        document.setTextSize(CGSize(width: 77, height: 33), for: id)
        #expect(document[id]?.bounds.size == CGSize(width: 77, height: 33))
        document.undo()
        #expect(!document.canUndo)
        #expect(document.annotations.isEmpty)
    }

    // MARK: Moving and resizing

    @Test mutating func aDragCountsFromItsBeginning() {
        let id = document.add(rectangle(100, 100))
        document.beginGesture()
        document.move(id, by: CGSize(width: 5, height: 0))
        document.move(id, by: CGSize(width: 20, height: 10))
        document.endGesture()
        #expect(document[id]?.bounds.origin == CGPoint(x: 120, y: 110))
        document.move(id, by: CGSize(width: 1, height: 1))
        #expect(document[id]?.bounds.origin == CGPoint(x: 121, y: 111))
        document.undo()
        document.undo()
        #expect(document[id]?.bounds.origin == CGPoint(x: 100, y: 100))
    }

    @Test mutating func resizingPastTheOtherSideAndBack() {
        let id = document.add(rectangle(100, 100))
        document.beginGesture()
        document.resize(id, dragging: .frame(.right), to: CGPoint(x: 40, y: 0))
        #expect(document[id]?.bounds == CGRect(x: 40, y: 100, width: 60, height: 60))
        document.resize(id, dragging: .frame(.right), to: CGPoint(x: 300, y: 0))
        document.endGesture()
        #expect(document[id]?.bounds == CGRect(x: 100, y: 100, width: 200, height: 60))
    }

    @Test mutating func cancellingAGestureRestores() {
        let id = document.add(rectangle(100, 100))
        document.beginGesture()
        document.move(id, by: CGSize(width: 50, height: 50))
        document.cancelGesture()
        #expect(document[id]?.bounds.origin == CGPoint(x: 100, y: 100))
        document.undo()
        #expect(document.annotations.isEmpty)
    }

    @Test mutating func aGestureWithoutChangesLeavesNoUndoStep() {
        document.beginGesture()
        document.endGesture()
        #expect(!document.canUndo)
    }

    @Test func freehandStretches() {
        let drawing = Annotation(shape: .freehand([.zero, CGPoint(x: 10, y: 20)]))
        let wide = drawing.resized(dragging: .frame(.bottomRight), to: CGPoint(x: 30, y: 40))
        #expect(wide.shape == .freehand([.zero, CGPoint(x: 30, y: 40)]))
    }

    @Test func textScalesItsFont() throws {
        let text = Annotation(shape: .text("Olá", frame: CGRect(x: 0, y: 0, width: 60, height: 30)), style: AnnotationStyle(fontSize: 20))
        let large = text.resized(dragging: .frame(.bottomRight), to: CGPoint(x: 120, y: 60))
        #expect(large.style.fontSize == 40)
        #expect(large.bounds == CGRect(x: 0, y: 0, width: 120, height: 60))
        let small = text.resized(dragging: .frame(.topLeft), to: CGPoint(x: 60, y: 30))
        #expect(small.style.fontSize == Annotation.fontSizes.lowerBound)
        #expect(small.bounds.maxX == 60 && small.bounds.maxY == 30)
    }

    // MARK: Hit testing

    @Test mutating func theFrontmostWins() {
        let back = document.add(rectangle(100, 100, filled: true))
        let front = document.add(rectangle(150, 120, filled: true))
        document.select(nil)
        #expect(document.annotation(at: CGPoint(x: 160, y: 130)) == front)
        #expect(document.annotation(at: CGPoint(x: 110, y: 110)) == back)
        #expect(document.annotation(at: CGPoint(x: 500, y: 500)) == nil)
    }

    @Test mutating func outlinesAreHollowUntilSelected() {
        let id = document.add(rectangle(100, 100, 200, 200))
        document.select(nil)
        #expect(document.annotation(at: CGPoint(x: 200, y: 200)) == nil)
        #expect(document.annotation(at: CGPoint(x: 102, y: 200)) == id)
        document.select(id)
        #expect(document.annotation(at: CGPoint(x: 200, y: 200)) == id)
        #expect(document.handle(at: CGPoint(x: 301, y: 299)) == .frame(.bottomRight))
        #expect(document.handle(at: CGPoint(x: 200, y: 200)) == nil)
    }

    @Test func linesAndEllipses() {
        let line = Annotation(shape: .line(start: .zero, end: CGPoint(x: 100, y: 100)))
        #expect(line.contains(CGPoint(x: 50, y: 53), tolerance: 4))
        #expect(!line.contains(CGPoint(x: 50, y: 70), tolerance: 4))
        #expect(!line.contains(CGPoint(x: 120, y: 120), tolerance: 4))
        let ellipse = Annotation(shape: .ellipse(CGRect(x: 0, y: 0, width: 200, height: 100)))
        #expect(ellipse.contains(CGPoint(x: 0, y: 50), tolerance: 2))
        #expect(!ellipse.contains(CGPoint(x: 100, y: 50), tolerance: 2))
        #expect(!ellipse.contains(CGPoint(x: 3, y: 3), tolerance: 2))
        #expect(line.handle(at: CGPoint(x: 98, y: 99), tolerance: 5) == .end)
    }

    // MARK: Order and numbers

    @Test mutating func order() {
        let ids = (0..<3).map { document.add(rectangle(CGFloat($0) * 10, 0)) }
        document.bringToFront(ids[0])
        #expect(document.annotations.map(\.id) == [ids[1], ids[2], ids[0]])
        document.sendBackward(ids[0])
        #expect(document.annotations.map(\.id) == [ids[1], ids[0], ids[2]])
        document.sendToBack(ids[2])
        #expect(document.annotations.map(\.id) == [ids[2], ids[1], ids[0]])
        document.bringForward(ids[2])
        #expect(document.annotations.map(\.id) == [ids[1], ids[2], ids[0]])
        document.undo()
        #expect(document.annotations.map(\.id) == [ids[2], ids[1], ids[0]])
    }

    @Test mutating func numbersStayConsecutive() {
        let ids = (0..<4).map { document.add(Annotation(shape: .step(number: 99, center: CGPoint(x: $0 * 50, y: 50)))) }
        #expect(numbers(document) == [1, 2, 3, 4])
        document.remove(ids[1])
        #expect(numbers(document) == [1, 2, 3])
        document.bringToFront(ids[0])
        #expect(document[ids[0]]?.shape == .step(number: 1, center: CGPoint(x: 0, y: 50)))
        document.setStepNumber(1, for: ids[3])
        #expect(document[ids[3]]?.shape == .step(number: 1, center: CGPoint(x: 150, y: 50)))
        #expect(document[ids[0]]?.shape == .step(number: 2, center: CGPoint(x: 0, y: 50)))
        #expect(numbers(document).sorted() == [1, 2, 3])
        document.duplicate(ids[0])
        #expect(numbers(document).sorted() == [1, 2, 3, 4])
        document.undo()
        document.undo()
        document.undo()
        document.undo()
        #expect(numbers(document) == [1, 2, 3, 4])
    }

    // MARK: Style, crop, undo

    @Test mutating func styleChangesRemeasureText() throws {
        let added = document.addText("Olá", at: .zero, style: style)
        let id = try #require(added)
        document.setTextSize(CGSize(width: 50, height: 25), for: id)
        var blue = style
        blue.color = .blue
        document.setStyle(blue, for: id)
        #expect(document[id]?.bounds.size == CGSize(width: 50, height: 25))
        blue.fontSize = 80
        document.setStyle(blue, for: id)
        #expect(try #require(document[id]).bounds.height > 60)
    }

    @Test mutating func cropIsWholePixelsInsideTheImage() {
        document.setCrop(CGRect(x: 10.4, y: -50, width: 200.2, height: 150))
        #expect(document.crop == CGRect(x: 10, y: 0, width: 201, height: 100))
        #expect(document.outputSize == PixelSize(width: 201, height: 100))
        document.setCrop(CGRect(x: 995, y: 595, width: 2, height: 2))
        #expect(document.crop == CGRect(x: 992, y: 592, width: 8, height: 8))
        document.setCrop(document.baseRect)
        #expect(document.crop == nil)
        document.undo()
        #expect(document.crop != nil)
        document.setCrop(CGRect(x: 5000, y: 0, width: 10, height: 10))
        #expect(document.crop == nil)
    }

    @Test mutating func aNewChangeForgetsRedo() {
        document.add(rectangle(0, 0))
        document.undo()
        #expect(document.canRedo)
        document.add(rectangle(10, 0))
        #expect(!document.canRedo)
    }

    @Test mutating func undoHasALimit() {
        for index in 0..<AnnotationDocument.undoLimit + 20 { document.add(rectangle(CGFloat(index), 0)) }
        while document.canUndo { document.undo() }
        #expect(document.annotations.count == 20)
    }

    @Test mutating func undoDropsALostSelection() {
        document.add(rectangle(0, 0))
        document.undo()
        #expect(document.selectedID == nil)
        #expect(document.isPristine)
    }

    @Test mutating func codableKeepsTheContentOnly() throws {
        document.add(rectangle(1, 2))
        document.add(Annotation(shape: .step(number: 1, center: CGPoint(x: 5, y: 5))))
        document.addText("Olá", at: .zero, style: style)
        document.setCrop(CGRect(x: 0, y: 0, width: 300, height: 300))
        let copy = try JSONDecoder().decode(AnnotationDocument.self, from: JSONEncoder().encode(document))
        #expect(copy.annotations == document.annotations)
        #expect(copy.crop == document.crop)
        #expect(copy.baseSize == document.baseSize)
        #expect(!copy.canUndo)
        #expect(copy.selectedID == nil)
    }
}

struct ArrowGeometryTests {
    @Test func headPointsAtTheEnd() {
        let outline = ArrowGeometry.outline(from: .zero, to: CGPoint(x: 100, y: 0), lineWidth: 4)
        #expect(outline.count == 7)
        #expect(outline[3] == CGPoint(x: 100, y: 0))
        #expect(outline.map(\.x).min() == 0)
        #expect(abs(outline.map(\.y).reduce(0, +)) < 0.001)
    }

    @Test func shortArrowsAreAllHead() {
        let outline = ArrowGeometry.outline(from: .zero, to: CGPoint(x: 0, y: 6), lineWidth: 10)
        #expect(outline.allSatisfy { $0.y >= -0.001 && $0.y <= 6.001 })
        #expect(ArrowGeometry.outline(from: .zero, to: .zero, lineWidth: 4).isEmpty)
    }
}
