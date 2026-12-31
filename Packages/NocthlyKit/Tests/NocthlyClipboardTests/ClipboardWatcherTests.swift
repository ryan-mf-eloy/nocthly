import Foundation
import NocthlyCore
import Testing
@testable import NocthlyClipboard

@MainActor
struct ClipboardWatcherTests {
    private typealias Pace = ClipboardWatcher.Pace

    // MARK: Keeping

    @Test func whatIsCopiedGoesIn() async throws {
        let desk = Desk()
        await desk.start()
        #expect(desk.status.state == .watching)
        await desk.copy("um")
        await desk.copy("dois")
        #expect(desk.clips.texts == ["dois", "um"])
        let clip = try #require(desk.clips.all.last)
        #expect(clip.source == .mail)
        #expect(desk.time.now.timeIntervalSince(clip.copiedAt) < 3)
        #expect(desk.status.refusal == nil)
    }

    @Test func whatWasThereBeforeStaysOut() async {
        let desk = Desk(isOn: false)
        desk.board.copy("de antes")
        await desk.start()
        #expect(desk.status.state == .off)
        desk.settings.settings.clipboard.isEnabled = true
        await desk.wait(5)
        #expect(desk.clips.all.isEmpty)
        await desk.copy("depois")
        #expect(desk.clips.texts == ["depois"])
    }

    @Test func copyingTheSameAgainBringsItToTheTop() async {
        let desk = Desk()
        await desk.start()
        for text in ["um", "dois", "um"] { await desk.copy(text) }
        #expect(desk.clips.texts == ["um", "dois"])
    }

    @Test func anAppThatWritesInStepsIsReadWhenItIsDone() async {
        let desk = Desk()
        await desk.start()
        desk.board.copy("x")
        // Seen, and not read yet.
        await desk.wait(Pace.normal)
        #expect(desk.board.reads.isEmpty)
        desk.board.fill([[PasteType.text: Data("segredo".utf8), "org.nspasteboard.ConcealedType": Data("segredo".utf8)]])
        await desk.wait(1)
        #expect(desk.clips.all.isEmpty)
        #expect(desk.refusal == .concealed)
        #expect(desk.board.reads.isEmpty)
    }

    @Test func whatChangesWhileItIsReadIsDropped() async {
        let desk = Desk()
        await desk.start()
        var isFirst = true
        desk.board.onRead = {
            guard isFirst else { return }
            isFirst = false
            desk.board.copy("o segundo")
        }
        await desk.copy("o primeiro")
        await desk.wait(1)
        #expect(desk.clips.texts == ["o segundo"])
    }

    @Test func anImageIsWrittenSmallerOnTheWay() async throws {
        let desk = Desk(compress: { _ in samplePNG })
        await desk.start()
        desk.board.copy([[PasteType.tiff: Data(repeating: 1, count: ClipReader.Limit.looseImage + 1)]])
        await desk.wait(1)
        let clip = try #require(desk.clips.all.first)
        #expect(clip.pixelWidth == 1_200)
        #expect(desk.clips.payload(of: clip.id)?.items.first?.representations.map(\.type) == [PasteType.png])
    }

    @Test func whatComesFromThePhoneIsNeverFetched() async {
        let desk = Desk()
        await desk.start()
        await desk.copy("do iPhone", [PasteType.remote: ""])
        #expect(desk.clips.all.isEmpty)
        #expect(desk.board.reads.isEmpty)
        #expect(desk.refusal == nil)
    }

    // MARK: Refusing

    @Test func aMarkIsNeverRead() async {
        let desk = Desk()
        await desk.start()
        await desk.copy("segredo", ["org.nspasteboard.ConcealedType": "segredo", PasteType.source: "org.keepassxc.keepassxc"])
        #expect(desk.clips.all.isEmpty)
        #expect(desk.board.reads.isEmpty)
        #expect(desk.status.refusal == ClipRefusal(reason: .concealed, date: desk.status.refusal?.date ?? .distantPast))
    }

    @Test func aMarkThatOnlyTheWholePasteboardHasCounts() async {
        let desk = Desk()
        await desk.start()
        desk.board.copy([[PasteType.text: Data("oi".utf8)]], extraTypes: ["com.agilebits.onepassword"])
        await desk.wait(1)
        #expect(desk.refusal == .concealed)
        #expect(desk.clips.all.isEmpty)
    }

    /// An app that writes snippets borrows the clipboard and gives it back. The person hears nothing about a password.
    @Test func whatPassesByIsLeftOutWithoutAWord() async {
        let desk = Desk()
        await desk.start()
        await desk.copy("tangerina")
        await desk.copy("Atenciosamente, Ana", ["org.nspasteboard.TransientType": ""])
        await desk.copy("tangerina")
        #expect(desk.clips.texts == ["tangerina"])
        #expect(desk.refusal == nil)
        // The empty clipboard of right after is of the snippet, not of what was there before.
        await desk.copy("Atenciosamente, Ana", ["org.nspasteboard.TransientType": ""])
        desk.board.clear()
        await desk.wait(2)
        #expect(desk.clips.texts == ["tangerina"])
    }

    @Test func nothingIsReadFromAPasswordAppNorWithAPasswordFieldActive() async {
        let desk = Desk()
        desk.world.frontApp = .onePassword
        await desk.start()
        await desk.copy("segredo")
        #expect(desk.status.refusal?.reason == .passwordApp)
        #expect(desk.status.refusal?.appName == "1Password")
        desk.world.activate(.safari)
        await desk.wait(5)
        desk.world.isSecureInputOn = true
        await desk.copy("segredo")
        #expect(desk.refusal == .passwordField)
        #expect(desk.board.reads.isEmpty)
        #expect(desk.clips.all.isEmpty)
        desk.world.isSecureInputOn = false
        await desk.copy("oi")
        #expect(desk.clips.texts == ["oi"])
        // The last one refused is still told.
        #expect(desk.refusal == .passwordField)
    }

    @Test func aPasswordAppThatWasLeftInAHurryCounts() async {
        let desk = Desk()
        desk.world.frontApp = .onePassword
        await desk.start()
        await desk.wait(1.2)
        desk.board.copy("segredo")
        desk.world.activate(.safari)
        await desk.wait(1)
        #expect(desk.refusal == .passwordApp)
        #expect(desk.clips.all.isEmpty)
        // And only for a moment.
        await desk.wait(3)
        await desk.copy("oi")
        #expect(desk.clips.texts == ["oi"])
        #expect(desk.clips.all.first?.source == .safari)
    }

    /// Between two looks nobody knows which of the two apps it was, so the one that was there first gets it, and a password
    /// app that opens right after does not take an ordinary copy away.
    @Test func aCopyBelongsToTheAppThatWasThere() async {
        let desk = Desk()
        desk.world.frontApp = .safari
        await desk.start()
        await desk.wait(5)
        desk.board.copy("um endereço")
        desk.world.activate(.onePassword)
        await desk.wait(1)
        #expect(desk.clips.texts == ["um endereço"])
        #expect(desk.clips.all.first?.source == .safari)
    }

    @Test func theAppAndThePageAreReadBeforeTheContent() async {
        let desk = Desk()
        await desk.start()
        await desk.copy("segredo", [PasteType.page: "chrome-extension://nngceckbapebfimnlniiiahkandclblb/popup.html"])
        #expect(desk.refusal == .passwordApp)
        #expect(desk.board.reads == [PasteType.page])
        desk.board.forgetReads()
        await desk.copy("segredo", [PasteType.source: "me.proton.pass.electron"])
        #expect(desk.status.refusal?.appName == "Proton Pass")
        #expect(desk.board.reads == [PasteType.source])
        #expect(desk.clips.all.isEmpty)
    }

    @Test func excludedAppsAndSecretsFollowTheSettings() async {
        let desk = Desk()
        desk.settings.settings.clipboard.excludedApps = ["com.apple.Notes"]
        await desk.start()
        desk.world.activate(.notes)
        await desk.wait(3)
        await desk.copy("da nota")
        #expect(desk.status.refusal?.appName == "Notes")
        desk.world.activate(.mail)
        await desk.wait(3)
        await desk.copy("x7KpQ2mVb9LtRw")
        #expect(desk.refusal == .looksLikePassword)
        #expect(desk.clips.all.isEmpty)
        desk.settings.settings.clipboard.refusesSecrets = false
        desk.settings.settings.clipboard.excludedApps = []
        await desk.copy("x7KpQ2mVb9LtRw")
        #expect(desk.clips.texts == ["x7KpQ2mVb9LtRw"])
    }

    @Test func whatIsTooBigIsTold() async {
        let desk = Desk()
        await desk.start()
        desk.board.copy([[PasteType.png: Data(count: ClipReader.Limit.image + 1)]])
        await desk.wait(1)
        #expect(desk.refusal == .tooLarge)
    }

    @Test func whatTheDiskDoesNotTakeIsTold() async {
        let desk = Desk()
        await desk.start()
        desk.clips.isFull = true
        await desk.copy("um")
        #expect(desk.refusal == .notWritten)
        #expect(desk.status.state == .watching)
        desk.clips.isFull = false
        await desk.copy("dois")
        #expect(desk.clips.texts == ["dois"])
    }

    @Test func thousandsOfFilesAreNotReadToFindOutThatTheyAreMany() async {
        let desk = Desk()
        await desk.start()
        desk.board.copy((0..<2_000).map { [PasteType.file: Data("file:///Users/ana/\($0)".utf8), PasteType.source: Data("com.apple.finder".utf8)] })
        await desk.wait(1)
        #expect(desk.refusal == .tooLarge)
        #expect(desk.board.reads.isEmpty)
        #expect(desk.clips.all.isEmpty)
    }

    // MARK: Emptied

    @Test(arguments: [true, false]) func aCopyThatIsEmptiedSoonAfterWasAPassword(isEmptied: Bool) async {
        let desk = Desk()
        await desk.start()
        await desk.copy("antes")
        await desk.copy("tangerina")
        #expect(desk.clips.texts == ["tangerina", "antes"])
        await desk.wait(60)
        if isEmptied { desk.board.clear() } else { desk.board.copy("") }
        await desk.wait(2)
        #expect(desk.clips.texts == ["antes"])
        #expect(desk.refusal == .cleared)
        // Emptied once more, and the one from before has nothing to do with it.
        desk.board.clear()
        await desk.wait(2)
        #expect(desk.clips.texts == ["antes"])
    }

    @Test func emptiedMuchLaterItStays() async {
        let desk = Desk()
        await desk.start()
        await desk.copy("tangerina")
        await desk.wait(95)
        desk.board.clear()
        await desk.wait(2)
        #expect(desk.clips.texts == ["tangerina"])
        #expect(desk.refusal == nil)
    }

    /// A private window lets what was copied there go after some minutes. It says nothing when it copies.
    @Test(arguments: [true, false]) func whatAPrivateWindowLetsGoIsTakenOut(isCounted: Bool) async {
        let desk = Desk()
        desk.world.frontApp = .safari
        await desk.start()
        await desk.copy("tangerina")
        await desk.wait(480)
        #expect(desk.clips.texts == ["tangerina"])
        if isCounted { desk.board.clear() } else { desk.board.fill([]) }
        await desk.wait(130)
        #expect(desk.clips.all.isEmpty)
        #expect(desk.refusal == .cleared)
    }

    @Test func whatABrowserLeavesOnTheClipboardStays() async {
        let desk = Desk()
        desk.world.frontApp = .safari
        await desk.start()
        await desk.copy("tangerina")
        await desk.wait(610)
        desk.board.clear()
        await desk.wait(2)
        #expect(desk.clips.texts == ["tangerina"])
        #expect(desk.refusal == nil)
    }

    @Test func anAppThatClearsBeforeWritingDoesNotTakeTheLastOneAway() async {
        let desk = Desk()
        await desk.start()
        await desk.copy("tangerina")
        desk.board.clear()
        await desk.wait(Pace.normal + Pace.settling)
        // The same change count, and now there is something.
        desk.board.fill([[PasteType.text: Data("abacate".utf8)]])
        await desk.wait(2)
        #expect(desk.clips.texts == ["abacate", "tangerina"])
        #expect(desk.refusal == nil)
    }

    @Test func onlyTheNewestCanBeTakenOutAndNeverAPinnedOne() async throws {
        let desk = Desk()
        await desk.start()
        await desk.copy("fixado")
        desk.clips.setPinned(true, id: try #require(desk.clips.all.first?.id))
        desk.board.clear()
        await desk.wait(2)
        #expect(desk.clips.texts == ["fixado"])
        #expect(desk.refusal == nil)
        // Something refused came after it.
        await desk.copy("comum")
        await desk.copy("segredo", ["org.nspasteboard.ConcealedType": ""])
        desk.board.clear()
        await desk.wait(2)
        #expect(desk.clips.texts == ["comum", "fixado"])
        #expect(desk.refusal == .concealed)
    }

    @Test func aPasswordThatIsEmptiedWhileNobodyLooksIsTakenOutLater() async {
        let desk = Desk()
        await desk.start()
        await desk.copy("tangerina")
        desk.world.send(.away(.locked))
        await desk.wait(60)
        desk.board.clear()
        await desk.wait(600)
        #expect(desk.clips.texts == ["tangerina"])
        desk.world.send(.back(.locked))
        await desk.wait(2)
        #expect(desk.clips.all.isEmpty)
        #expect(desk.refusal == .cleared)
    }

    @Test func aPasswordThatIsEmptiedDuringAPauseIsTakenOutAfterIt() async {
        let desk = Desk()
        await desk.start()
        await desk.copy("tangerina")
        desk.watcher.pause(until: nil)
        await desk.settle()
        desk.board.clear()
        await desk.wait(60)
        desk.watcher.resume()
        await desk.wait(1)
        #expect(desk.clips.all.isEmpty)
        #expect(desk.refusal == .cleared)
    }

    // MARK: When it looks

    @Test func offMeansNoTimer() async {
        let desk = Desk(isOn: false)
        await desk.start()
        await desk.wait(600)
        #expect(desk.time.waits.isEmpty)
        desk.settings.settings.clipboard.isEnabled = true
        await desk.wait(10)
        #expect(!desk.time.waits.isEmpty)
        desk.settings.settings.clipboard.isEnabled = false
        await desk.settle()
        #expect(desk.time.pending.isEmpty)
        #expect(desk.status.state == .off)
        await desk.copy("ninguém viu")
        #expect(desk.clips.all.isEmpty)
        #expect(desk.board.reads.isEmpty)
    }

    @Test func itLooksLessWhenNobodyTouchesTheMac() async {
        let desk = Desk()
        await desk.start()
        #expect(desk.time.pending == [Pace.normal])
        desk.world.idleTime = 61
        await desk.wait(1)
        #expect(desk.time.pending == [Pace.idle])
        desk.world.idleTime = 0
        await desk.wait(3)
        #expect(desk.time.pending == [Pace.normal])
    }

    @Test(arguments: [WorldEvent.Absence.screenOff, .locked, .asleep, .otherUser]) func itDoesNotLookWhenNobodyCanCopy(absence: WorldEvent.Absence) async {
        let desk = Desk()
        await desk.start()
        desk.world.send(.away(absence))
        await desk.settle()
        #expect(desk.time.pending.isEmpty)
        #expect(desk.status.state == .watching)
        desk.board.copy("de outro aparelho")
        await desk.wait(60)
        #expect(desk.clips.all.isEmpty)
        desk.world.send(.back(absence))
        await desk.wait(0.2)
        #expect(desk.clips.texts == ["de outro aparelho"])
        #expect(desk.time.pending == [Pace.normal])
    }

    @Test func oneReasonToStopIsEnough() async {
        let desk = Desk()
        await desk.start()
        for absence in [WorldEvent.Absence.locked, .screenOff] { desk.world.send(.away(absence)) }
        desk.world.send(.back(.screenOff))
        await desk.settle()
        #expect(desk.time.pending.isEmpty)
        desk.world.send(.back(.locked))
        await desk.settle()
        #expect(desk.time.pending == [Pace.normal])
    }

    /// The signals of the lock are not documented. The lock screen being in front says the same, and so does any other app.
    @Test func theLockScreenInFrontStopsItAndAnyOtherAppStartsIt() async {
        let desk = Desk()
        await desk.start()
        desk.world.activate(.lockScreen)
        await desk.settle()
        #expect(desk.time.pending.isEmpty)
        desk.world.activate(.safari)
        await desk.settle()
        #expect(desk.time.pending == [Pace.normal])
    }

    @Test func stoppingLeavesNothingBehind() async {
        let desk = Desk()
        await desk.start()
        desk.watcher.stop()
        await desk.settle()
        #expect(desk.time.pending.isEmpty)
        desk.watcher.pause(until: desk.time.now + 60)
        await desk.settle()
        #expect(desk.time.pending.isEmpty)
        await desk.copy("depois do fim")
        #expect(desk.clips.all.isEmpty)
    }

    // MARK: Pausing

    @Test func aPauseEndsByItself() async {
        let desk = Desk()
        await desk.start()
        let end = desk.time.now + 3_600
        desk.watcher.pause(until: end)
        await desk.settle()
        #expect(desk.status.state == .paused(until: end))
        #expect(desk.time.pending == [3_600])
        await desk.copy("durante")
        #expect(desk.board.reads.isEmpty)
        await desk.wait(3_700)
        #expect(desk.status.state == .watching)
        // What was copied during the pause stays out.
        #expect(desk.clips.all.isEmpty)
        await desk.copy("depois")
        #expect(desk.clips.texts == ["depois"])
    }

    @Test func aPauseWithoutAnEndLastsUntilThePersonSaysSo() async {
        let desk = Desk()
        await desk.start()
        desk.watcher.pause(until: nil)
        await desk.wait(100_000)
        #expect(desk.status.state == .paused(until: nil))
        #expect(desk.time.pending.isEmpty)
        desk.watcher.resume()
        await desk.settle()
        await desk.copy("depois")
        #expect(desk.status.state == .watching)
        #expect(desk.clips.texts == ["depois"])
    }

    @Test func theLastWordCountsWhenTheyComeTogether() async {
        let desk = Desk()
        await desk.start()
        desk.watcher.pause(until: nil)
        desk.watcher.resume()
        await desk.settle()
        #expect(desk.status.state == .watching)
    }

    @Test func aPauseLastsWhenTheAppOpensAgain() async {
        let desk = Desk()
        desk.settings.settings.clipboard.pausedUntil = .distantFuture
        await desk.start()
        #expect(desk.status.state == .paused(until: nil))
        #expect(desk.time.pending.isEmpty)
        // Switching it off and on is a way out too.
        desk.settings.settings.clipboard.isEnabled = false
        await desk.settle()
        desk.settings.settings.clipboard.isEnabled = true
        await desk.settle()
        #expect(desk.status.state == .watching)
        #expect(desk.settings.settings.clipboard.pausedUntil == nil)
    }

    @Test func aPauseThatEndedWhileTheAppWasClosedIsOver() async {
        let desk = Desk()
        desk.settings.settings.clipboard.pausedUntil = desk.time.now - 5
        await desk.start()
        #expect(desk.status.state == .watching)
    }

    // MARK: What macOS allows

    @Test func theQuestionOfMacOSComesRightAfterSwitchingItOn() async {
        let desk = Desk(isOn: false)
        desk.board.access = .undecided
        desk.board.copy("de antes")
        await desk.start()
        #expect(desk.board.reads.isEmpty)
        desk.settings.settings.clipboard.isEnabled = true
        await desk.settle()
        #expect(desk.board.reads == [PasteType.text])
        #expect(desk.clips.all.isEmpty)
        #expect(desk.status.state == .watching)
    }

    @Test(arguments: [["org.nspasteboard.ConcealedType"], [PasteType.remote]]) func theQuestionIsNotWorthReadingASecret(types: [String]) async {
        let desk = Desk(isOn: false)
        desk.board.access = .undecided
        desk.board.copy("segredo", Dictionary(uniqueKeysWithValues: types.map { ($0, "") }))
        await desk.start()
        desk.settings.settings.clipboard.isEnabled = true
        await desk.settle()
        #expect(desk.board.reads.isEmpty)
    }

    /// Apple says of `.ask` that every reading asks. A yes to the first is no reason to bring the same question with every copy.
    @Test func whereEveryReadingAsksNothingIsReadUntilItIsAllowedForGood() async {
        let desk = Desk(isOn: false)
        desk.board.access = .undecided
        desk.board.onRead = { [board = desk.board] in board.access = .asks }
        desk.board.copy("de antes")
        await desk.start()
        desk.settings.settings.clipboard.isEnabled = true
        await desk.settle()
        #expect(desk.board.reads == [PasteType.text])
        #expect(desk.status.state == .blocked)
        for text in ["um", "dois"] { await desk.copy(text) }
        desk.watcher.resume()
        await desk.settle()
        #expect(desk.board.reads == [PasteType.text])

        desk.board.onRead = nil
        desk.board.access = .allowed
        desk.world.activate(.safari)
        await desk.settle()
        #expect(desk.status.state == .watching)
        await desk.copy("três")
        #expect(desk.clips.texts == ["três"])
    }

    /// With a secret on the clipboard when it was switched on, the question comes with the first copy that can be read. That one
    /// was allowed, so it stays.
    @Test func theCopyThatBroughtTheQuestionIsKept() async {
        let desk = Desk()
        desk.board.access = .undecided
        desk.board.onRead = { [board = desk.board] in board.access = .asks }
        await desk.start()
        await desk.copy("um")
        #expect(desk.clips.texts == ["um"])
        #expect(desk.status.state == .blocked)
        desk.board.forgetReads()
        await desk.copy("dois")
        #expect(desk.board.reads.isEmpty)
    }

    @Test(arguments: [PasteboardAccess.undecided, .asks]) func openingTheAppAsksNothing(access: PasteboardAccess) async {
        let desk = Desk()
        desk.board.access = access
        desk.board.copy("de antes")
        await desk.start()
        #expect(desk.board.reads.isEmpty)
    }

    @Test func deniedIsBlockedAndComesBackByItself() async {
        let desk = Desk()
        desk.board.access = .denied
        await desk.start()
        #expect(desk.status.state == .blocked)
        await desk.copy("um")
        #expect(desk.board.reads.isEmpty)
        #expect(desk.time.pending.isEmpty)
        // Only while the settings are there is it worth looking again and again.
        desk.world.activate(.systemSettings)
        await desk.settle()
        #expect(desk.time.pending == [1])
        desk.board.access = .allowed
        await desk.wait(1)
        #expect(desk.status.state == .watching)
        await desk.copy("dois")
        #expect(desk.clips.texts == ["dois"])
    }

    @Test func deniedLaterIsSeenWithTheNextCopy() async {
        let desk = Desk()
        await desk.start()
        desk.board.access = .denied
        await desk.copy("um")
        #expect(desk.status.state == .blocked)
        desk.board.access = .allowed
        desk.world.activate(.safari)
        await desk.settle()
        #expect(desk.status.state == .watching)
        #expect(desk.clips.all.isEmpty)
    }

    /// The person said no to the question. Reading again would ask again, with every copy.
    @Test func aReadingThatComesBackEmptyIsBlocked() async {
        let desk = Desk()
        desk.board.access = .undecided
        desk.board.isUnreadable = true
        desk.board.onRead = { [board = desk.board] in board.access = .asks }
        await desk.start()
        await desk.copy("um")
        #expect(desk.status.state == .blocked)
        desk.board.forgetReads()
        for _ in 0..<3 { await desk.copy("dois") }
        desk.world.activate(.safari)
        await desk.settle()
        #expect(desk.board.reads.isEmpty)
        #expect(desk.status.state == .blocked)
        // Until the person changes it in the System Settings.
        desk.board.isUnreadable = false
        desk.board.onRead = nil
        desk.board.access = .allowed
        desk.watcher.resume()
        await desk.settle()
        #expect(desk.status.state == .watching)
        await desk.copy("três")
        #expect(desk.clips.texts == ["três"])
    }

    /// Before macOS ever asked, it can also be an app that promised something and left. The next copy tells.
    @Test func whereNobodyWasAskedTheNextCopyIsAnotherTry() async {
        let desk = Desk()
        desk.board.access = .undecided
        desk.board.isUnreadable = true
        await desk.start()
        await desk.copy("um")
        #expect(desk.status.state == .blocked)
        desk.board.isUnreadable = false
        await desk.copy("dois")
        #expect(desk.status.state == .watching)
        #expect(desk.clips.texts == ["dois"])
    }

    @Test func whereReadingIsAllowedAnEmptyReadingIsOfTheOtherApp() async {
        let desk = Desk()
        desk.board.isUnreadable = true
        await desk.start()
        await desk.copy("um")
        #expect(desk.status.state == .watching)
        #expect(desk.clips.all.isEmpty)
    }

    @Test func theSwitchIsInTheSettingsOfMacOS() {
        let desk = Desk()
        desk.watcher.openSettings()
        #expect(desk.world.opened == 1)
    }

    // MARK: Putting back

    @Test func copyingFromTheHistoryBringsItToTheTopAndNotInAgain() async throws {
        let desk = Desk()
        await desk.start()
        await desk.copy("um", [PasteType.html: "<b>um</b>"])
        await desk.copy("dois")
        desk.world.activate(.notes)
        let first = try #require(desk.clips.all.last)
        desk.board.forgetReads()
        try await desk.watcher.copy(first.id, asPlainText: false)
        #expect(desk.board.types == [PasteType.html, PasteType.text, PasteType.fromHistory])
        await desk.wait(2)
        #expect(desk.clips.texts == ["um", "dois"])
        #expect(desk.clips.all.first?.source == .mail)
        #expect(desk.board.reads.isEmpty)
        // It is not a password because somebody emptied the clipboard after it.
        desk.board.clear()
        await desk.wait(2)
        #expect(desk.clips.texts == ["um", "dois"])
    }

    /// What another copy of the app put there, or this one before it opened again.
    @Test func whatIsMarkedAsFromTheHistoryIsNotNew() async {
        let desk = Desk()
        await desk.start()
        await desk.copy("da história", [PasteType.fromHistory: ""])
        #expect(desk.clips.all.isEmpty)
        #expect(desk.board.reads.isEmpty)
    }

    @Test func copyingWithoutFormattingIsOnlyTheText() async throws {
        let desk = Desk()
        await desk.start()
        let long = String(repeating: "a palavra ", count: ClipReader.Limit.shownCharacters / 5)
        await desk.copy(long, [PasteType.html: "<b>oi</b>", PasteType.rtf: "{\\rtf1 oi}"])
        try await desk.watcher.copy(try #require(desk.clips.all.first?.id), asPlainText: true)
        #expect(desk.board.types == [PasteType.text, PasteType.fromHistory])
        // All of it, not what is shown.
        #expect(desk.board.text == long)

        desk.board.copy(["a", "b"].map { [PasteType.file: Data("file:///Users/ana/\($0)".utf8), PasteType.text: Data($0.utf8)] })
        await desk.wait(1)
        try await desk.watcher.copy(try #require(desk.clips.all.first?.id), asPlainText: true)
        #expect(desk.board.text == "/Users/ana/a\n/Users/ana/b")
    }

    @Test func severalThingsGoBackAsSeveralThings() async throws {
        let desk = Desk()
        await desk.start()
        desk.board.copy(["a", "b"].map { [PasteType.file: Data("file:///Users/ana/\($0)".utf8)] })
        await desk.wait(1)
        try await desk.watcher.copy(try #require(desk.clips.all.first?.id), asPlainText: false)
        #expect(desk.board.items.map(\.types) == Array(repeating: [PasteType.file, PasteType.fromHistory], count: 2))
    }

    @Test func copyingWorksWhileItIsOffOrPaused() async throws {
        let desk = Desk()
        await desk.start()
        await desk.copy("um")
        desk.settings.settings.clipboard.isEnabled = false
        await desk.settle()
        try await desk.watcher.copy(try #require(desk.clips.all.first?.id), asPlainText: false)
        #expect(desk.board.text == "um")
    }

    @Test func whatCannotBeCopiedIsSaid() async throws {
        let desk = Desk()
        await desk.start()
        await #expect(throws: ClipboardError.gone) { try await desk.watcher.copy(UUID(), asPlainText: false) }
        await desk.copy("um")
        let id = try #require(desk.clips.all.first?.id)
        desk.board.refusesWriting = true
        await #expect(throws: ClipboardError.refused) { try await desk.watcher.copy(id, asPlainText: false) }
        for error in [ClipboardError.gone, .refused] { #expect(error.errorDescription?.isEmpty == false) }
    }

    /// The panel never comes to the front, so what this app copies would be of whoever is there.
    @Test func whatThisAppCopiesIsOfThisAppWhenItSaysSo() async {
        let desk = Desk()
        await desk.start()
        await desk.copy("uma resposta", [PasteType.source: "app.nocthly.Nocthly"])
        #expect(desk.clips.all.first?.source == .thisOne)
        await desk.copy("de outro", [PasteType.source: "com.apple.Safari"])
        #expect(desk.clips.all.first?.source == .mail)
    }

    // MARK: Forgetting

    @Test func theOldGoesAtTheStartOnceADayAndWhenTheTimeChanges() async {
        let desk = Desk()
        await desk.start()
        func prunings() -> Int { desk.clips.prunings.count }
        #expect(prunings() == 1)
        let first = desk.clips.prunings.first
        #expect(first?.limit == 1_000)
        #expect(first?.before == desk.time.now - 30 * 86_400)
        desk.time.go(to: desk.time.now + 86_300)
        await desk.settle()
        #expect(prunings() == 1)
        await desk.wait(101)
        #expect(prunings() == 2)
        desk.settings.settings.clipboard.keepsDays = 0
        await desk.settle()
        #expect(prunings() == 3)
        #expect(desk.clips.prunings.last?.before == .some(nil))
    }

    @Test func theOldGoesAtTheStartEvenWhenItIsOff() async {
        let desk = Desk(isOn: false)
        await desk.start()
        #expect(desk.clips.prunings.count == 1)
    }

    @Test func aBusyDayDoesNotGoFarBeyondTheLimit() async {
        let desk = Desk()
        await desk.start()
        for number in 0..<ClipboardWatcher.copiesPerPruning { await desk.copy("texto número \(number)") }
        await desk.wait(1)
        #expect(desk.clips.prunings.count == 2)
    }

    @Test func switchedOffWhileSomethingIsBeingSavedNothingBreaks() async {
        let desk = Desk()
        await desk.start()
        desk.clips.onSave = { desk.settings.settings.clipboard.isEnabled = false }
        await desk.copy("um")
        #expect(desk.status.state == .off)
        #expect(desk.time.pending.isEmpty)
        desk.clips.onSave = nil
        desk.settings.settings.clipboard.isEnabled = true
        await desk.settle()
        await desk.copy("dois")
        #expect(desk.clips.texts == ["dois", "um"])
    }
}
