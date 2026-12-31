import CoreGraphics
import Foundation
import NocthlyCore
import NocthlyDemo
import Testing
@testable import ClipboardFeature

private let somewhere = URL(filePath: "/clips/image")

private func picture(_ side: Int) -> CGImage? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
    return CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )?.makeImage()
}

@MainActor
struct ClipPicturesTests {
    @Test func theyFitTheBudgetAndTheOldestGoesFirst() async {
        let pictures = ClipPictures(budget: 100 * 100 * 4 * 2) { _, _ in picture(100) }
        let ids = (0..<3).map { _ in UUID() }
        for id in ids.prefix(2) { _ = await pictures.image(of: id, side: 100) { somewhere } }
        #expect(pictures.ready(ids[0], side: 100) != nil, "looking at it makes it recent")
        _ = await pictures.image(of: ids[2], side: 100) { somewhere }
        #expect(pictures.count == 2)
        #expect(pictures.cost <= 80_000)
        #expect(pictures.ready(ids[0], side: 100) != nil)
        #expect(pictures.ready(ids[1], side: 100) == nil)
        pictures.forget(ids[0])
        #expect(pictures.count == 1)
        pictures.forgetAll()
        #expect(pictures.count == 0 && pictures.cost == 0)
    }

    @Test func aPictureIsMadeOnce() async {
        let made = MutexBox(0)
        let pictures = ClipPictures { _, _ in
            made.withLock { $0 += 1 }
            return picture(10)
        }
        let id = UUID()
        for _ in 0..<3 { _ = await pictures.image(of: id, side: 100) { somewhere } }
        #expect(made.withLock { $0 } == 1)
        #expect(await pictures.image(of: UUID(), side: 100) { nil } == nil)
    }

    @Test func whatScrolledAwayIsNotMade() async {
        let made = MutexBox(0), isBusy = MutexBox(true)
        let pictures = ClipPictures(parallel: 1) { _, _ in
            made.withLock { $0 += 1 }
            while isBusy.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(1)) }
            return picture(10)
        }
        let first = Task { await pictures.image(of: UUID(), side: 100) { somewhere } }
        #expect(await eventually { made.withLock { $0 } == 1 })
        let passing = (0..<40).map { _ in Task { await pictures.image(of: UUID(), side: 100) { somewhere } } }
        await Task.yield()
        passing.forEach { $0.cancel() }
        isBusy.withLock { $0 = false }
        #expect(await first.value != nil)
        for task in passing { #expect(await task.value == nil) }
        #expect(made.withLock { $0 } == 1)
        #expect(await pictures.image(of: UUID(), side: 100) { somewhere } != nil, "and the next one gets its turn")
    }
}
