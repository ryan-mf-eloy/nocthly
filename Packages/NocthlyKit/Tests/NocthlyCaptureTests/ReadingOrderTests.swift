import CoreGraphics
import Foundation
import Testing
@testable import NocthlyCapture

struct ReadingOrderTests {
    private func line(_ text: String, _ x: CGFloat, _ y: CGFloat, width: CGFloat = 300, height: CGFloat = 20) -> TextFragment {
        TextFragment(text: text, frame: CGRect(x: x, y: y, width: width, height: height))
    }

    @Test func nothingGivesNothing() {
        #expect(ReadingOrder.text(from: []) == "")
    }

    @Test func fragmentsOfALineJoinFromLeftToRight() {
        let text = ReadingOrder.text(from: [
            line("tarde", 120, 12, width: 60), line("Boa", 10, 10, width: 40), line("mundo", 10, 40, width: 60),
        ])
        #expect(text == "Boa tarde\nmundo")
    }

    @Test func aLargeGapStartsAParagraph() {
        #expect(ReadingOrder.text(from: [line("a", 0, 0), line("b", 0, 26), line("c", 0, 100)]) == "a\nb\n\nc")
    }

    @Test func columnsAreReadOneAfterTheOther() {
        var fragments = [line("Título", 0, 0, width: 700, height: 30)]
        for row in 0..<4 {
            fragments.append(line("esquerda \(row)", 0, 80 + CGFloat(row) * 26))
            fragments.append(line("direita \(row)", 400, 81 + CGFloat(row) * 26))
        }
        let expected = "Título\n\nesquerda 0\nesquerda 1\nesquerda 2\nesquerda 3\n\ndireita 0\ndireita 1\ndireita 2\ndireita 3"
        #expect(ReadingOrder.text(from: fragments.reversed()) == expected)
    }

    @Test func tablesAreReadRowByRow() {
        var fragments: [TextFragment] = []
        for row in 0..<4 {
            fragments.append(line("nome\(row)", 0, CGFloat(row) * 26, width: 70))
            fragments.append(line("\(row)0", 400, CGFloat(row) * 26, width: 30))
        }
        #expect(ReadingOrder.text(from: fragments) == "nome0 00\nnome1 10\nnome2 20\nnome3 30")
    }
}
