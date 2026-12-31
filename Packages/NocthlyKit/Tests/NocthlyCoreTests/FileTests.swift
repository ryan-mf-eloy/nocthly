import Foundation
import NocthlyCore
import Testing

struct FileSupportTests {
    private func file(_ kind: FileAttachment.Kind, _ mimeType: String, bytes: Int = 1000, pages: Int? = nil, seconds: Double? = nil) -> FileAttachment {
        FileAttachment(name: "a", kind: kind, mimeType: mimeType, byteCount: bytes, pageCount: pages, duration: seconds)
    }

    @Test func onlyWhatAServiceOpensGoesWhole() {
        let pdf = file(.document, "application/pdf", pages: 10), video = file(.video, "video/mp4", seconds: 60)
        #expect(FileSupport.of(.anthropicAPI).share(of: pdf) == 0.1)
        #expect(FileSupport.of(.geminiAPI).share(of: video) != nil)
        #expect(FileSupport.of(.openAIAPI).share(of: video) == nil)
        for backend in BackendID.allCases where backend.usesSubscription || backend == .appleOnDevice {
            #expect(FileSupport.of(backend).share(of: pdf) == nil, "\(backend)")
        }
        #expect(FileSupport.of(.geminiAPI).share(of: file(.document, "application/x")) == nil)
    }

    @Test func thereIsALimitForEachMeasure() {
        let claude = FileSupport.of(.anthropicAPI), gemini = FileSupport.of(.geminiAPI)
        #expect(claude.share(of: file(.document, "application/pdf", pages: 101)) == nil)
        #expect(claude.share(of: file(.document, "application/pdf", bytes: 46_000_000, pages: 2)) == nil)
        #expect(gemini.share(of: file(.audio, "audio/mpeg", seconds: 3 * 3600)) == nil)
        #expect(gemini.share(of: file(.video, "video/mp4", seconds: 3000)) == nil)
    }

    @Test func theFirstFilesOfAQuestionComeFirst() {
        let files = [60, 50, 40].map { file(.document, "application/pdf", pages: $0) }
        #expect(FileSupport.of(.anthropicAPI).whole(files) == [files[0].id, files[2].id])
    }

    @Test func saysHowMuchThereIsOfAFile() {
        AppLanguage.speaking(.portuguese) {
            #expect(file(.document, "", pages: 1).measure == "1 página")
            #expect(file(.sheet, "", pages: 3).measure == "3 abas")
            #expect(file(.audio, "", seconds: 65.4).measure == "1:05")
            #expect(file(.video, "", seconds: 3725).measure == "1:02:05")
            #expect(file(.text, "", bytes: 1_200_000).measure == "1,2 MB")
            #expect(file(.text, "", bytes: 0).measure.isEmpty)
        }
        AppLanguage.speaking(.english) { #expect(file(.slides, "", pages: 8).measure == "8 slides") }
    }
}
