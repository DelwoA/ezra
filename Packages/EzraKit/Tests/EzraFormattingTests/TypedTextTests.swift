import Foundation
import Synchronization
import Testing

@testable import EzraFormatting

/// A message field, and somebody who types into it with the keyboard.
private struct Phone {
    var text = ""
    /// Behind the cursor.
    var after = ""
    var capitals = Capitals.sentences
    /// iOS shows the last letters only later.
    var lateLetters = 0
    var automatic = AutomaticChange()
    /// All that the keyboard may learn.
    var learned: [FinishedWord] = []

    var words: [String] { learned.map(\.text) }
    var cursor: CursorContext { CursorContext(before: text, after: after, field: nil) }

    /// "⌫" is delete.
    mutating func types(_ keys: String) {
        for key in keys {
            let shown = String(text.dropLast(lateLetters))
            if key == "⌫" {
                automatic.deleted()
                text.removeLast()
            } else {
                automatic.typed(String(key), before: text, capitals: capitals)
                text.append(key)
                learned += automatic.typing.finishedWords(before: shown).words
            }
            automatic.typing.see(cursor)
        }
    }

    /// Taps the word that the bar shows for what stands there now.
    mutating func taps(_ word: String, kind: SuggestedWord.Kind = .word) {
        let shown = SuggestedWord(text: word, kind: kind, atCursor: String(WordContext.split(text).word))
        guard let edit = shown.edit(at: cursor) else { return }
        let before = text
        automatic.tapped(edit, at: cursor, isKept: kind == .typed(isKnown: nil), capitals: capitals)
        text = text.dropLast(edit.deletions) + edit.insertion
        learned += automatic.typing.finishedWords(before: before).words
        automatic.typing.see(cursor)
    }

    /// The app sends the message and empties the field, or the user goes to another one.
    mutating func leaves() {
        text = ""
        automatic.typing.see(cursor)
        learned += automatic.typing.endMessage().words
    }
}

@Suite struct TypedTextTests {
    private var phone = Phone()

    /// Catches a word that counts while it can still change, one that counts twice, and the last one that never counts.
    @Test mutating func aWordCountsOnceTheNextIsFinished() {
        phone.types("oya kohomada")
        #expect(phone.words == [])
        phone.types(" ")
        #expect(phone.words == ["oya"])
        phone.types("machan, ")
        #expect(phone.words == ["oya", "kohomada"])
        phone.types("hari")
        phone.leaves()
        #expect(phone.words == ["oya", "kohomada", "machan", "hari"])
        #expect(phone.learned.map(\.isJoined) == [false, true, true, false])
        phone.types("oya kohomada ")
        #expect(phone.learned.dropFirst(4).map(\.isJoined) == [false], "another message")
    }

    /// Catches a password that a web page shows as text, and a user name.
    @Test mutating func aWordThatIsAloneInItsFieldIsNeverLearned() {
        for keys in ["zantheoya", "zantheoya ", " zantheoya", "zantheoy⌫⌫ya"] {
            phone.types(keys)
            phone.leaves()
        }
        #expect(phone.words == [])
        // Somebody else has written before it.
        phone.text = "hello "
        phone.types("zanthe")
        phone.leaves()
        #expect(phone.words == ["zanthe"])
    }

    /// Catches a password in a field that says what it is for, also one that says so only later.
    @Test mutating func aPrivateFieldLeavesNothing() {
        phone.automatic.typing.isPrivate = true
        phone.types("oya kohomada machan ")
        phone.taps("hari")
        phone.leaves()
        #expect(
            phone.automatic.typing
                == {
                    var empty = TypedText()
                    empty.isPrivate = true
                    return empty
                }())
        phone.automatic.typing.isPrivate = false
        phone.types("oya kohomada")
        phone.automatic.typing.isPrivate = true
        phone.automatic.typing.isPrivate = false
        phone.leaves()
        #expect(phone.words == [])
    }

    /// Catches a slip that is learned although it was repaired, a repaired word that is not, and one that hangs on to
    /// the word that stood there before.
    @Test mutating func onlyWhatStaysCounts() {
        phone.types("oya kohomda⌫⌫ada machan ")
        #expect(phone.words == ["oya", "kohomada"])
        // Back into words that have counted already.
        phone.types("⌫⌫⌫⌫⌫⌫⌫⌫⌫⌫a enna ")
        #expect(phone.words == ["oya", "kohomada", "kohomaa"])
        #expect(phone.learned.last?.isJoined == false)
        phone.leaves()
        #expect(phone.words.suffix(1) == ["enna"])
        // Without a new letter.
        phone.types("oya kohomadas machan ")
        phone.types(String(repeating: "⌫", count: 9) + " enna ")
        #expect(phone.words.suffix(3) == ["oya", "kohomadas", "kohomada"])
    }

    /// Catches a word that counts again because a mark or a space behind it was changed.
    @Test mutating func aMarkMakesNoOtherWord() {
        phone.types("oya kohomada machan ")
        #expect(phone.words == ["oya", "kohomada"])
        phone.types(String(repeating: "⌫", count: 8) + ". enna so ")
        #expect(phone.words == ["oya", "kohomada", "enna"])
    }

    /// Catches a dictated or pasted word that is learned from the keys, and one that is joined to it.
    @Test mutating func whatTheKeysHaveNotTypedDoesNotCount() {
        phone.types("oya ")
        phone.automatic.forget()
        phone.text += "dictated words "
        phone.types("machan enna ")
        phone.leaves()
        #expect(phone.words == ["machan", "enna"])
        #expect(phone.learned.map(\.isJoined) == [false, true])
        // The end of a word that was there already.
        phone.text = "koho"
        phone.types("mada machan ")
        phone.leaves()
        #expect(phone.words.dropFirst(2) == ["machan"])
    }

    /// Catches a word that is learned although the user has moved the cursor into it or the app has changed it.
    @Test mutating func theRecordHasToAgreeWithTheText() {
        phone.types("oya kohomada")
        phone.text = "oya koho"
        phone.after = "mada"
        phone.automatic.typing.see(phone.cursor)
        phone.types("x machan ")
        #expect(phone.words == [], "one word of the new place is not known, and one is not finished")
        phone.after = ""
        phone.leaves()
        #expect(phone.words == ["machan"])

        phone.types("oya kohomada")
        phone.text = "Oya Kohomada"
        phone.automatic.typing.see(phone.cursor)
        phone.leaves()
        #expect(phone.words == ["machan"])
        // The rest of the word stands behind the cursor.
        phone.after = "mada"
        phone.types("oya koho")
        phone.after = "mada"
        phone.automatic.typing.see(phone.cursor)
        phone.after = ""
        phone.text = ""
        phone.learned += phone.automatic.typing.endMessage().words
        #expect(phone.words == ["machan", "oya"])
    }

    /// Catches fast typing after which nothing is learned, and an iOS that shows only the last line.
    @Test mutating func iOSMayBeLateOrShowLess() {
        phone.lateLetters = 2
        phone.types("oya kohomada machan ")
        #expect(phone.words == ["oya", "kohomada"])
        // Nothing counts before iOS has shown it.
        phone.leaves()
        phone.lateLetters = 9
        phone.learned = []
        phone.types("oya kohomada machan ")
        #expect(phone.words == [])
        phone.lateLetters = 0
        phone.leaves()
        #expect(phone.words == ["oya", "kohomada", "machan"], "it was there before the message went")
        phone.types("oya kohomada\n")
        phone.text = ""
        phone.types("machan enna ")
        #expect(phone.words.suffix(3) == ["oya", "kohomada", "machan"])
        #expect(phone.learned.last?.isJoined == false)
    }

    /// Catches a tapped word that does not count, that is taken for a slip, or that does not appear in the chart.
    @Test mutating func aTappedWordCountsAndIsChosen() {
        phone.types("oya koh")
        phone.taps("kohomada")
        #expect(phone.text == "oya kohomada ")
        phone.taps("machan", kind: .next)
        phone.types("nm")
        phone.taps("nm", kind: .typed(isKnown: nil))
        phone.types("enna ")
        #expect(phone.words == ["oya", "kohomada", "machan", "nm"])
        #expect(phone.learned.map(\.isChosen) == [false, true, true, true])
        #expect(phone.learned.map(\.wasOffered) == [false, true, true, false])
        #expect((phone.learned.dropFirst().allSatisfy { $0.isJoined }))
        // It was changed afterwards.
        phone.taps("hari", kind: .next)
        phone.types("⌫⌫o x ")
        #expect(phone.learned.last?.text == "haro" && phone.learned.last?.isChosen == false)
    }

    /// Catches a phrase of which only a part counts.
    @Test mutating func aTappedPhraseCountsWordForWord() {
        phone.types("let me")
        phone.taps("know if you", kind: .next)
        phone.types("can ")
        #expect(phone.words == ["let", "me", "know", "if", "you"])
        #expect((phone.learned.dropFirst().allSatisfy { $0.isJoined }))
    }

    /// Catches a tapped word that takes the place of letters that the keys have not typed, and one of which nobody knows
    /// how it begins.
    @Test mutating func aTapCanFinishWhatWasThere() {
        phone.text = "so koh"
        phone.taps("kohomada")
        phone.types("oya ")
        #expect(phone.text == "so kohomada oya ")
        #expect(phone.words == [], "the first letters were there")
        phone.leaves()
        // Nothing of it stays.
        phone.text = "so Kho"
        phone.taps("kohomada")
        phone.types("oya ")
        #expect(phone.text == "so kohomada oya ")
        #expect(phone.words == ["oya", "kohomada"])
    }

    /// Catches a chart that counts a word that the bar never had, or had only for another word.
    @Test mutating func theBarHadIt() {
        func bar(_ words: [(String, SuggestedWord.Kind)]) -> Suggestions {
            Suggestions(words: words.map { SuggestedWord(text: $0.0, kind: $0.1, atCursor: "") })
        }
        phone.automatic.typing.offered(bar([("Oya", .next)]))
        phone.types("oya ko")
        phone.automatic.typing.offered(
            bar([("kohomada", .word), ("ko", .typed(isKnown: false)), ("machan", .next)]))
        phone.types("homada machan ko enna x ")
        #expect(phone.words == ["oya", "kohomada", "machan", "ko", "enna"])
        #expect(phone.learned.map(\.wasOffered) == [true, true, true, false, false])
    }

    /// Catches a text replacement that is learned as if it had been typed, and a neighbour that is joined to it.
    @Test mutating func whatTheKeyboardWritesByItselfIsNotTyped() {
        func types(_ word: String, as text: String) {
            phone.types(word)
            let before = phone.text
            let change = phone.automatic.change(endedBy: " ", before: before, capitals: .sentences) { _ in
                text
            }
            phone.automatic.typed(" ", before: before)
            phone.automatic.record(change!, at: phone.cursor)
            phone.text = before.dropLast(word.count) + text + " "
            phone.learned += phone.automatic.typing.finishedWords(before: before).words
            phone.automatic.typing.see(phone.cursor)
        }
        phone.types("oya ")
        types("omw", as: "on my way")
        phone.types("machan enna ")
        #expect(phone.words == ["oya", "machan"])
        #expect(phone.learned.last?.isJoined == false)
        phone.leaves()
        phone.types("so ")
        types("i'm", as: "I'm")
        phone.types("here now ")
        #expect(phone.words.suffix(3) == ["so", "I'm", "here"])
        #expect(phone.learned.last?.isJoined == true)
    }

    /// Catches a capital that the field asks for and that looks like the user's own.
    @Test mutating func aFieldThatWantsCapitalsSaysNothingAboutThem() {
        phone.capitals = .words
        phone.types("Oya Kohomada Machan ")
        #expect((phone.learned.allSatisfy { $0.startsSentence }))
        phone.leaves()
        phone.capitals = .sentences
        phone.types("Oya Kohomada Machan ")
        #expect(phone.learned.last?.startsSentence == false)
    }

    /// Catches a whole message, or a long address, that stays in memory.
    @Test mutating func itHoldsOnlyTheLastWords() throws {
        func held() -> String { String(describing: phone.automatic.typing) }
        phone.types("saffron velvet thunder copper meadow ")
        #expect(!held().contains("thunder") && held().contains("copper"))
        phone.types(String(repeating: "abcd", count: 100))
        #expect(held().count < 1_500)
        phone.leaves()
        #expect(phone.automatic.typing == TypedText())
        // Also if nobody takes the words.
        for word in ["saffron ", "a ", "b ", "c ", "d ", "e ", "f ", "g ", "anchor "] {
            phone.automatic.typed(word, before: phone.text)
            phone.text += word
        }
        #expect(!held().contains("saffron") && held().contains("anchor"))
    }
}

/// The files as they would be on the disk, and somebody who breaks them.
private final class Folder: Sendable {
    private struct State {
        var files: TypedMemory.Files? = (nil, nil, nil)
        var isLocked = false
        var isFull = false
        var writes = 0
        var reads = 0
        /// Another keyboard saves this just before the next writes.
        var rivals: [Data] = []
    }
    private let state = Mutex(State())
    struct Refused: Error {}

    var files: TypedMemory.Files? {
        get { state.withLock(\.files) }
        set { state.withLock { $0.files = newValue } }
    }
    var isLocked: Bool {
        get { state.withLock(\.isLocked) }
        set { state.withLock { $0.isLocked = newValue } }
    }
    var isFull: Bool {
        get { state.withLock(\.isFull) }
        set { state.withLock { $0.isFull = newValue } }
    }
    var writes: Int { state.withLock(\.writes) }
    var reads: Int { state.withLock(\.reads) }
    var rivals: [Data] {
        get { state.withLock(\.rivals) }
        set { state.withLock { $0.rivals = newValue } }
    }

    func read() throws -> TypedMemory.Files? {
        state.withLock { $0.reads += 1 }
        if isLocked { throw Refused() }
        return files
    }
    func writeSpoken(_ data: Data, replacing old: Data?) throws -> Bool {
        if isLocked || isFull || files == nil { throw Refused() }
        return state.withLock {
            if !$0.rivals.isEmpty { $0.files?.spoken = $0.rivals.removeFirst() }
            guard $0.files?.spoken == old else { return false }
            $0.files?.spoken = data
            $0.writes += 1
            return true
        }
    }
    func write(_ data: Data, replacing old: Data?) throws -> Bool {
        if isLocked || isFull || files == nil { throw Refused() }
        return state.withLock {
            if !$0.rivals.isEmpty { $0.files?.typed = $0.rivals.removeFirst() }
            guard $0.files?.typed == old else { return false }
            $0.files?.typed = data
            $0.writes += 1
            return true
        }
    }
    var typed: String { String(decoding: files?.typed ?? Data(), as: UTF8.self) }
    var spoken: String { String(decoding: files?.spoken ?? Data(), as: UTF8.self) }
}

@Suite struct TypedMemoryTests {
    private let folder = Folder()
    private let keys = TypedMemory(vocabulary: vocabulary)

    @discardableResult private func open(_ name: String = "a", isUsed: Bool = true) async -> Memory? {
        await keys.open(name, isUsed: isUsed, read: folder.read)
    }
    @discardableResult private func saveIfDue() async -> Memory? {
        await keys.saveIfDue(read: folder.read, write: folder.write)
    }
    @discardableResult private func save() async -> Memory? {
        await keys.save(read: folder.read, write: folder.write)
    }
    @discardableResult private func type(_ text: String) async -> Memory? {
        await keys.learn(TypedWords(words: FinishedWord.words(in: text)))
    }
    /// Thirty other words, each in a sentence of its own.
    private func wait() async { await type(MemoryWriter.fillers.prefix(30).joined(separator: ". ") + ".") }

    /// Catches a new word that helps only after the next start of the keyboard, and one that never reaches the file.
    @Test func whatIsTypedCountsAtOnceAndIsSaved() async throws {
        #expect(await open() != nil)
        await type("oya kohomada")
        await wait()
        let memory = try #require(await type("oya kohomada"))
        #expect(memory.typed.words["kohomada"]?.use.uses == 2)
        #expect(folder.writes == 0)
        #expect(await keys.isSaveDue == false)
        await wait()
        #expect(await keys.isSaveDue)
        var saved = try #require(await save())
        #expect(await keys.isSaveDue == false)
        #expect(folder.files?.typed == saved.typed.data())
        #expect(folder.typed.contains("w kohomada 2 0"))
        await save()
        #expect(folder.writes == 1, "nothing new")
    }

    /// Catches a password that is typed twice to confirm it, in a field with other words.
    @Test func whatIsTypedTwiceToConfirmStaysHidden() async throws {
        _ = await open()
        await type("so zantheoya zantheoya")
        await type("so zantheoya")
        await save()
        #expect(!folder.typed.contains("zantheoya"))
    }

    /// Catches words from before the erase that are written into the new folder, in the file or in memory.
    @Test func erasedWordsDoNotComeBack() async throws {
        _ = await open()
        await type("oya kohomada")
        await wait()
        await type("oya kohomada")
        // The app has erased everything while the keyboard was open.
        folder.files = nil
        #expect(await save() == nil)
        #expect(folder.writes == 0)
        folder.files = (nil, nil, nil)
        #expect(await open("b")?.typed.words.isEmpty == true)
        await save()
        #expect(folder.writes == 0)
        // The new folder was there before the keyboard saved.
        await type("oya kohomada")
        #expect(await open("c")?.typed.finished == 0)
        await save()
        #expect(folder.writes == 0)
        let again = try #require(await type("oya kohomada"))
        #expect(again.typed.words.isEmpty, "only its second use")
    }

    /// Catches a keyboard that writes over what another one has saved.
    @Test func whatAnotherKeyboardHasSavedStays() async throws {
        _ = await open()
        await type("oya")
        var other = MemoryWriter()
        try other.type("saffron", times: 3)
        folder.files?.typed = other.typed
        #expect(try #require(await save()).typed.words["saffron"]?.use.uses == 3)
        #expect(folder.typed.contains("w saffron 3 0"))
        #expect(try MemoryCounts(folder.files?.typed).hasSeen("oya"))
    }

    /// Catches words that are lost because the iPhone was locked or full, and a file that is written over because it
    /// could not be read.
    @Test func whatCannotBeSavedWaits() async throws {
        folder.isLocked = true
        #expect(await open() == nil)
        #expect(await type("oya") == nil, "nobody knows what is there")
        folder.isLocked = false
        _ = await open()
        await type("oya")
        (folder.isLocked, folder.isFull) = (true, false)
        #expect(await save() != nil)
        #expect(await open() != nil, "what was read before still helps")
        (folder.isLocked, folder.isFull) = (false, true)
        #expect(await save() != nil)
        #expect(await open()?.typed.hasSeen("oya") == true)
        folder.isFull = false
        await save()
        #expect(try MemoryCounts(folder.files?.typed).hasSeen("oya"))
        #expect(try MemoryCounts(folder.files?.typed).finished == 1)
    }

    /// Catches a keyboard that keeps everything while it cannot save.
    @Test func itKeepsNoMoreThanItMay() async throws {
        _ = await open()
        folder.isFull = true
        await type("oya")
        for _ in 0..<TypedMemory.mostWaiting { await type("the") }
        folder.isFull = false
        await save()
        #expect(try MemoryCounts(folder.files?.typed).finished == TypedMemory.mostWaiting)
        #expect(try MemoryCounts(folder.files?.typed).hasSeen("oya") == false)
    }

    /// Catches a keyboard that writes over the file of a later build, and one that brings back what was forgotten
    /// because it cannot read that.
    @Test(arguments: ["memory 2 a1 5", nil]) func whatItDoesNotUnderstandIsLeftAlone(typed: String?) async {
        _ = await open()
        await type("oya")
        if let typed { folder.files?.typed = Data(typed.utf8) } else { folder.files?.yours = Data("{".utf8) }
        #expect(await save() == nil)
        #expect(await open() == nil)
        #expect(await type("oya") == nil)
        #expect(folder.writes == 0)
        #expect(folder.typed == typed ?? "")
    }

    /// Catches a word that the user has forgotten on the page, and that the open keyboard writes back.
    @Test func whatWasForgottenInTheMeantimeStaysForgotten() async throws {
        _ = await open()
        await type("oya kohomada")
        await wait()
        let memory = try #require(await type("oya kohomada"))
        var yours = YourWords()
        yours.forget(try #require(memory.items(with: vocabulary).first { $0.text == "kohomada" }))
        folder.files?.yours = try yours.data
        #expect(await save()?.typed.words["kohomada"] == nil)
        #expect(!folder.typed.contains("kohomada"))
    }

    /// The user forgets a word, and types nothing more, or has turned learning or all of it off. Catches a word that stays
    /// in the file for good, and one that is written again at each appearance.
    @Test(arguments: [true, false]) func aForgottenWordLeavesTheFileWithoutAnyTyping(isUsed: Bool)
        async throws
    {
        var writer = MemoryWriter()
        try writer.type("oya kohomada", times: 3)
        folder.files?.typed = writer.typed
        await open(isUsed: isUsed)
        await saveIfDue()
        #expect(folder.writes == 0, "nothing to forget")
        writer.yours.forget(try #require(try writer.item("kohomada")))
        folder.files?.yours = try writer.yours.data
        #expect(await (open(isUsed: isUsed) != nil) == isUsed)
        #expect(await (saveIfDue() != nil) == isUsed)
        #expect(folder.writes == 1 && !folder.typed.contains("kohomada"))
        #expect(folder.typed.contains("w oya 3 0"))
        await open(isUsed: isUsed)
        await saveIfDue()
        #expect(folder.writes == 1)
    }

    /// Catches a forgotten word that stays readable in a line that nobody understands, although the file is written anew.
    @Test func cleaningAlsoDropsDamagedLines() async throws {
        var writer = MemoryWriter()
        try writer.type("oya kohomada", times: 3)
        writer.yours.forget(try #require(try writer.item("kohomada")))
        let damaged =
            String(decoding: try #require(writer.typed), as: UTF8.self) + "w kohomada x 2\nwkohomada"
        folder.files = (Data(damaged.utf8), nil, try writer.yours.data)
        await open()
        await saveIfDue()
        #expect(!folder.typed.contains("kohomada") && folder.typed.contains("w oya 3 0"))
    }

    /// The keyboard is ended before it could save, or the iPhone is locked. Catches a word that is only looked for once.
    @Test func aForgottenWordGoesAtTheNextAppearance() async throws {
        var writer = MemoryWriter()
        try writer.type("oya kohomada", times: 3)
        writer.yours.forget(try #require(try writer.item("kohomada")))
        folder.files = (writer.typed, nil, try writer.yours.data)
        folder.isFull = true
        await open()
        await saveIfDue()
        #expect(folder.typed.contains("kohomada"))
        folder.isFull = false
        await open()
        await saveIfDue()
        #expect(!folder.typed.contains("kohomada"))
    }

    /// The page says what Undo gives back. Catches a word that is hidden for ever, or that the keyboard brings back with
    /// counts that it should no longer have.
    @Test func afterUndoTheWordCanBeLearnedAgain() async throws {
        var writer = MemoryWriter()
        try writer.type("oya kohomada", times: 3)
        try writer.say("oya kohomada", times: 2)
        let before = writer.yours
        writer.yours.forget(try #require(try writer.item("kohomada")))
        folder.files = (writer.typed, writer.spoken, try writer.yours.data)
        await open()
        #expect(await saveIfDue()?.spoken.words["oya"]?.use.uses == 2, "the dictations are still there")
        folder.files?.yours = try before.data
        #expect(await open()?.typed.words["kohomada"] == nil)
        #expect(await saveIfDue()?.spoken.words["kohomada"]?.use.uses == 2)
        for _ in 0..<2 {
            await type("oya kohomada")
            await wait()
        }
        await save()
        #expect(folder.typed.contains("w kohomada 2 0"))
    }

    /// Another keyboard saves between the look at the file and the write. Catches the words of either being lost.
    @Test func aSaveStartsOverWhenAnotherKeyboardWasFaster() async throws {
        await open()
        await type("oya")
        var other = MemoryWriter()
        try other.type("saffron", times: 3)
        folder.rivals = [try #require(other.typed)]
        #expect(try #require(await save()).typed.words["saffron"]?.use.uses == 3)
        #expect(folder.writes == 1 && folder.typed.contains("w saffron 3 0"))
        #expect(try MemoryCounts(folder.files?.typed).hasSeen("oya"))
        #expect(try MemoryCounts(folder.files?.typed).finished == MemoryCounts(other.typed).finished + 1)
    }

    /// Catches a save that never ends, and one that gives up its words.
    @Test func aSaveThatIsAlwaysTooLateWaits() async throws {
        await open()
        await type("oya")
        var other = MemoryWriter()
        for _ in 0..<4 {
            try other.type("saffron")
            folder.rivals.append(try #require(other.typed))
        }
        await save()
        #expect(folder.writes == 0 && folder.rivals.count == 1)
        folder.rivals = []
        await save()
        #expect(try MemoryCounts(folder.files?.typed).hasSeen("oya"))
    }

    /// Catches a keyboard that reads and writes everything again with each word while saving fails.
    @Test func afterAFailedSaveItWaitsForMoreWords() async throws {
        await open()
        folder.isFull = true
        for _ in 0..<50 { await type("the") }
        #expect(await keys.isSaveDue)
        await saveIfDue()
        let reads = folder.reads
        for _ in 0..<49 {
            await type("the")
            await saveIfDue()
        }
        #expect(folder.reads == reads)
        folder.isFull = false
        await type("the")
        await saveIfDue()
        #expect(try MemoryCounts(folder.files?.typed).finished == 100)
    }

    /// Catches a tap on an emoji that teaches nothing, and one that is written down at its first use.
    @Test func anEmojiIsLearnedAtTheSecondTap() async throws {
        _ = await open()
        let emoji = SuggestedEmoji(
            emoji: Emoji(text: "☑️", takesTone: false), text: "☑️", name: "Check", isDictated: false)
        _ = await keys.learn(TypedWords(emoji))
        await save()
        #expect(!folder.typed.contains("check"))
        _ = await keys.learn(TypedWords(emoji))
        await save()
        #expect(folder.typed.contains("e ☑️ check 2 0"))
        #expect(try MemoryCounts(folder.files?.typed).finished == 0, "it is no word")
    }

    // MARK: Dictations that the keyboard writes

    @discardableResult private func dictate(_ text: String) async -> Memory? {
        await keys.learn(spoken: text, read: folder.read, write: folder.writeSpoken)
    }
    private func dictateOthers() async {
        await dictate(MemoryWriter.fillers.prefix(30).joined(separator: ". ") + ".")
    }

    /// Catches a dictation that the bar only knows after the next start, one that is lost with the keyboard, and one that
    /// takes the typed words with it.
    @Test func aDictationCountsAtOnceAndIsSaved() async throws {
        await open()
        await type("oya")
        await dictate("oya kohomada")
        await dictateOthers()
        let memory = try #require(await dictate("oya kohomada"))
        #expect(memory.spoken.words["kohomada"]?.use.uses == 2)
        #expect(memory.typed.finished == 1)
        #expect(folder.spoken.contains("w kohomada 2 0"))
        #expect(folder.files?.typed == nil, "the typed words wait for their own save")
    }

    /// Catches a password that is dictated alone, or a text that is written while nothing may be learned.
    @Test func aSingleWordAndAnErasedFolderTeachNothing() async throws {
        await open()
        #expect(await dictate("kohomada") != nil)
        #expect(folder.writes == 0)
        folder.files = nil
        #expect(await dictate("oya kohomada") == nil)
        #expect(folder.writes == 0)
    }

    /// Two keyboards dictate one after the other. Catches the words of either being lost.
    @Test func aDictationStartsOverWhenAnotherKeyboardWasFaster() async throws {
        await open()
        var other = MemoryWriter()
        try other.say("saffron tea", times: 3)
        folder.rivals = [try #require(other.spoken)]
        #expect(try #require(await dictate("oya kohomada")).spoken.words["saffron"]?.use.uses == 3)
        #expect(folder.writes == 1)
        #expect(try MemoryCounts(folder.files?.spoken).hasSeen("oya"))
        #expect(try MemoryCounts(folder.files?.spoken).finished == MemoryCounts(other.spoken).finished + 2)
    }

    /// The user forgets a word that was only dictated, and has turned learning off or not. Catches a word that stays in
    /// the file for good, and one that is written again at each appearance.
    @Test(arguments: [true, false]) func aForgottenWordLeavesTheDictationsToo(isUsed: Bool) async throws {
        var writer = MemoryWriter()
        try writer.say("oya kohomada", times: 3)
        writer.yours.forget(try #require(try writer.item("kohomada")))
        folder.files = (nil, writer.spoken, try writer.yours.data)
        for _ in 0..<2 {
            await open(isUsed: isUsed)
            let memory = await keys.forgetSpoken(read: folder.read, write: folder.writeSpoken)
            #expect((memory != nil) == isUsed)
        }
        #expect(folder.writes == 1)
        #expect(!folder.spoken.contains("kohomada") && folder.spoken.contains("w oya 3 0"))
    }

    /// The iPhone is locked or full. Catches a bar that loses what it knew, and a file of a later build that is replaced.
    @Test func whatCannotBeWrittenChangesNothing() async throws {
        var writer = MemoryWriter()
        try writer.say("oya kohomada", times: 3)
        folder.files = (nil, writer.spoken, nil)
        await open()
        folder.isFull = true
        #expect(await dictate("saffron tea")?.spoken.words["kohomada"]?.use.uses == 3)
        folder.isFull = false
        folder.files?.spoken = Data("memory 2 a1 5".utf8)
        #expect(await dictate("saffron tea") == nil)
        #expect(folder.spoken == "memory 2 a1 5")
    }
}
