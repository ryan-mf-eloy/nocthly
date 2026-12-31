import Foundation
import NocthlyCore
import Testing
@testable import ClipboardFeature

@MainActor
struct ClipWordsTests {
    @Test func everyRefusalSaysWhatAndWhyInBothLanguages() {
        for reason in ClipRefusal.Reason.allCases {
            for app in [nil, "1Password"] {
                let refusal = ClipRefusal(reason: reason, date: noon, appName: app)
                let words = [AppLanguage.portuguese, .english].map { inLanguage($0) { ClipWords.refusal(refusal) } }
                #expect(words.allSatisfy { !$0.what.isEmpty && !$0.why.isEmpty })
                #expect(words[0] != words[1])
            }
        }
    }

    @Test func onlyAGuessCanBeTurnedOff() {
        #expect(ClipRefusal.Reason.allCases.filter(ClipWords.canBeAllowed) == [.privateKey, .token, .cardNumber, .looksLikePassword])
    }

    @Test func daysHaveNames() {
        inLanguage(.portuguese) {
            func day(_ days: Double) -> String { ClipWords.heading(.day(noon.addingTimeInterval(-86_400 * days)), now: noon, calendar: utc) }
            #expect(day(0) == "Hoje")
            #expect(day(1) == "Ontem")
            #expect(day(10).contains("janeiro"))
            #expect(!day(10).contains("2027"))
            #expect(day(40).contains("2026"))
            #expect(ClipWords.heading(.pinned, now: noon, calendar: utc) == "Fixados")
        }
    }

    @Test func aPinnedOneSaysItsDay() {
        inLanguage(.english) {
            #expect(ClipWords.moment(of: clip("a", minutes: 9_000, isPinned: true), now: noon, calendar: utc).contains("Jan"))
            #expect(ClipWords.moment(of: clip("a", isPinned: true), now: noon, calendar: utc) == ClipWords.time(noon))
        }
    }

    @Test func theFolderOfAFileIsWhatPeopleCallIt() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        #expect(ClipWords.place(of: home.appending(path: "Desktop/plan.pdf")) == "~/Desktop")
        #expect(ClipWords.place(of: home.appending(path: "plan.pdf")) == "~")
        #expect(ClipWords.place(of: URL(filePath: "/Volumes/Disk/plan.pdf")) == "/Volumes/Disk")
        #expect(ClipWords.place(of: URL(filePath: home.path + "2/plan.pdf")) == home.path + "2")
    }

    @Test func voiceOverHearsWhatTheEyeSees() {
        inLanguage(.english) {
            func words(_ clip: Clip) -> String { ClipWords.description(of: clip, face: ClipFace(clip), now: noon) }
            #expect(words(clip("#8B7CFF", .color)).hasPrefix("Color #8B7CFF, from Example"))
            #expect(words(clip("/a/one.pdf\n/a/two.pdf", .files)).hasPrefix("one.pdf and two.pdf"))
            #expect(words(clip("a", isPinned: true)).hasSuffix("pinned"))
            #expect(words(Clip(kind: .image, copiedAt: noon, pixelWidth: 10, pixelHeight: 20)).hasPrefix("Image, 10 × 20"))
        }
    }
}

struct ClipSearchTests {
    private func found(_ query: String, _ text: String) -> [String] { ClipSearch.ranges(of: ClipSearch.words(in: query), in: text).map { String(text[$0]) } }

    @Test func wordsAreFoundWithoutCaseOrAccents() {
        #expect(found("video", "O Vídeo e os vídeos") == ["Vídeo", "vídeo"])
        #expect(found("a b", "ab b a") == ["a", "b", "a"])
        #expect(found("  ", "abc").isEmpty)
    }

    /// The search looks at the beginning of words, and marking something else would be a riddle.
    @Test func onlyTheBeginningOfAWordCounts() {
        #expect(found("art", "start art artist") == ["art", "art"])
        #expect(found("#8b", "color #8B7CFF") == ["#8B"])
    }

    @Test func whatWasFoundIsInSight() {
        let text = String(repeating: "nothing here ", count: 40) + "the secret garden is open"
        let sample = ClipFace.sample(of: text, isCode: false).text
        let excerpt = ClipSearch.excerpt(of: text, sample: sample, words: ["garden"], isCode: false)
        #expect(excerpt.hasPrefix("…"))
        #expect(excerpt.prefix(60).contains("garden"))
        #expect(ClipSearch.excerpt(of: text, sample: sample, words: ["nothing"], isCode: false) == sample)
        #expect(ClipSearch.excerpt(of: text, sample: sample, words: ["elsewhere"], isCode: false) == sample)
    }
}
