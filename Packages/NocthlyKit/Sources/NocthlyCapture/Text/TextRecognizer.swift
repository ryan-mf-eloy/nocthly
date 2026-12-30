import CoreGraphics
import Foundation
import NocthlyCore
import Vision

/// Reads the text of an image on this Mac, in Portuguese and English.
public struct TextRecognizer: Sendable {
    public init() {}

    /// The text in reading order. Empty when the image has none.
    public func text(in image: CGImage) async throws -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        // The first language decides close calls, so it follows the interface.
        let identifiers = AppLanguage.current == .portuguese ? ["pt-BR", "en-US"] : ["en-US", "pt-BR"]
        request.recognitionLanguages = identifiers.map { Locale.Language(identifier: $0) }
        request.automaticallyDetectsLanguage = true

        let observations = try await request.perform(on: image, orientation: nil)
        let size = CGSize(width: image.width, height: image.height)
        return ReadingOrder.text(from: observations.compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            // Vision measures from the bottom left corner, from 0 to 1.
            let box = observation.boundingBox.cgRect
            let frame = CGRect(
                x: box.minX * size.width, y: (1 - box.maxY) * size.height,
                width: box.width * size.width, height: box.height * size.height
            )
            return TextFragment(text: candidate.string, frame: frame)
        })
    }
}
