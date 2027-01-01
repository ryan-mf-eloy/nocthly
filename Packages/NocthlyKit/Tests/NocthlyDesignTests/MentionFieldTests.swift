import Foundation
import Testing
@testable import NocthlyDesign

@Suite struct MentionFieldTests {
    private let mentions = [NSRange(location: 5, length: 6), NSRange(location: 20, length: 4)]

    @Test func theCaretJumpsOverAMention() {
        #expect(MentionMath.caret(6, from: 5, around: mentions) == 11 && MentionMath.caret(10, from: 11, around: mentions) == 5)
        for place in [0, 5, 11, 20, 24] { #expect(MentionMath.caret(place, from: 0, around: mentions) == place) }
    }

    @Test func aMentionIsDeletedWhole() {
        #expect(MentionMath.deletion(NSRange(location: 10, length: 1), around: mentions) == mentions[0])
        #expect(MentionMath.deletion(mentions[0], around: mentions) == nil && MentionMath.deletion(NSRange(location: 11, length: 1), around: mentions) == nil)
        #expect(MentionMath.selection(NSRange(location: 8, length: 14), around: mentions) == NSRange(location: 5, length: 19))
    }
}
