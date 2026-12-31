import CoreGraphics
import Foundation
import NocthlyCapture
import NocthlyCore
import Vision

/// A word read in a picture and where it is, from 0 to 1 with the origin at the top left.
nonisolated struct FoundWord: Hashable, Sendable {
    var text: String
    var box: CGRect
}

/// Finds where in a picture the words of a search are, so that the match can be lit.
///
/// The history keeps the text of a picture and not the places. Those are read again, one picture at a time and only
/// for what a search has on screen.
@MainActor
final class WordFinder {
    typealias Reader = @Sendable (URL) async -> [FoundWord]

    static let shared = WordFinder()

    private let read: Reader
    private let limit: Int
    private var known: [(url: URL, stamp: Date?, words: [FoundWord])] = []
    /// The one being read. The next waits for it.
    private var reading: Task<Void, Never>?

    init(limit: Int = 60, read: @escaping Reader = { await WordReader.words(at: $0) }) {
        self.limit = limit
        self.read = read
    }

    /// - Returns: the places of every word that has one of `terms` in it, or nothing when they are not all there.
    func places(of query: String, in item: CaptureItem) async -> [CGRect] {
        let terms = query.split(whereSeparator: \.isWhitespace).map { SearchText.folded(String($0)) }
        guard item.kind == .screenshot, !terms.isEmpty, !item.recognizedText.isEmpty else { return [] }
        let words = await words(of: item.fileURL).map { (SearchText($0.text), $0.box) }
        return words.filter { word, _ in terms.contains { word.contains($0) } }.map(\.1)
    }

    private func words(of url: URL) async -> [FoundWord] {
        while let reading {
            await reading.value
            if Task.isCancelled { return [] }
        }
        let stamp = await CaptureStore.stamp(of: url)
        if let found = known.last(where: { $0.url == url && $0.stamp == stamp }) { return found.words }
        guard reading == nil else { return await words(of: url) }
        guard !Task.isCancelled else { return [] }
        let task = Task { [read] in
            let words = await read(url)
            known.removeAll { $0.url == url }
            known.append((url, stamp, words))
            if known.count > limit { known.removeFirst() }
            reading = nil
        }
        reading = task
        await task.value
        return known.last { $0.url == url }?.words ?? []
    }
}

private nonisolated enum WordReader {
    /// Large enough for the text of an app, and four times less work than a whole display.
    private static let side: CGFloat = 1800

    @concurrent static func words(at url: URL) async -> [FoundWord] {
        guard let image = ThumbnailDecoder.image(at: url, side: side) else { return [] }
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        let lines = (try? await request.perform(on: image, orientation: nil)) ?? []
        return lines.flatMap { line -> [FoundWord] in
            guard let text = line.topCandidates(1).first else { return [] }
            return text.string.split(whereSeparator: \.isWhitespace).compactMap { word in
                guard let box = text.boundingBox(for: word.startIndex..<word.endIndex)?.boundingBox.cgRect else { return nil }
                // Vision measures from the bottom left corner.
                return FoundWord(text: String(word), box: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
            }
        }
    }
}
