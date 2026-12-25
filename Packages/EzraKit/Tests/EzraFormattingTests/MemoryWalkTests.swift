import Foundation
import Testing

@testable import EzraFormatting

/// Goes at random through all that the page can do, while words are counted on both sides and the files are cleaned.
/// Catches what no single example shows: a page and files that disagree, a change that takes something else away, and
/// something forgotten that comes back.
@Suite struct MemoryWalkTests {
    @Test(arguments: 0..<30) func thePageSaysWhatTheFilesKeep(seed: UInt64) throws {
        var walk = MemoryWalk(seed: seed)
        for _ in 0..<30 {
            try walk.step()
            let problems = walk.problems
            #expect(problems.isEmpty, "\(walk.steps)")
            guard problems.isEmpty else { return }
        }
    }
}

/// The same seed gives the same numbers, so a problem can be repeated.
private struct SplitMix: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var number = (state ^ (state >> 30)) &* 0xBF58_476D_1CE4_E5B9
        number = (number ^ (number >> 27)) &* 0x94D0_49BB_1331_11EB
        return number ^ (number >> 31)
    }
}

private struct MemoryWalk {
    /// They run into each other: a word in two spellings, one that is two words, and one that is a part of another.
    static let words = ["velvet", "thundar", "thunder", "zanthe", "zanthemay", "may", "perera"]
    static let wanted = [
        "Thunder", "thundar", "Zanthe May", "Zanthe Perera", "Zanthemay", "May", "Zanthe", "Velvet Thunder",
        "Velvet Thunderstorm", "velvet", "May Perera",
    ]

    /// No word is in a list here, so that each one is the user's.
    private static let list = Vocabulary(words: Data(), nextWords: Data())

    private var numbers: SplitMix
    private var memory = Memory.empty
    /// What the page shows.
    private var items: [MemoryItem] = []
    /// The words from before the last change, and what Undo has to leave alone. After forgetting, that is nothing: a
    /// keyboard may have cleaned its file by then.
    private var before: (yours: YourWords, seen: Set<String>)?
    /// All that the user has ever forgotten. It can come back when no file has it any more.
    private var forgotten: Set<String> = []
    /// How to get to a problem again.
    private(set) var steps: [String] = []
    private(set) var problems: [String] = []

    init(seed: UInt64) { numbers = SplitMix(state: seed) }

    /// The lines of both files that are not forgotten, as they were counted.
    private var seen: Set<String> { lines.filter { !memory.yours.hides($0) } }
    private var lines: Set<String> { Set(memory.typed.keys + memory.spoken.keys) }

    mutating func step() throws {
        let text = Self.wanted.randomElement(using: &numbers)!
        switch (Int.random(in: 0..<14, using: &numbers), items.randomElement(using: &numbers)) {
        case (5..<8, let item?): try correct(item, to: text)
        case (8..<10, let item?): forget(item)
        case (10, _):
            let emoji = Bool.random(using: &numbers) ? "🎉" : nil
            try change("add \(emoji ?? "") \(text)") { try $0.yours.add(text, emoji: emoji) }
        // A correction can make a phrase longer than what the user may add.
        case (11, let item?) where MemoryKey.words(of: item.key).count <= YourWords.mostWords:
            try change("confirm \(item.name)") { try $0.yours.confirm(item) }
        case (12, _): undo()
        case (13, _): clean()
        default: write()
        }
        compare()
    }

    /// As `MemoryLearner` does it, but the first use counts already.
    private mutating func write() {
        let words = (0..<Int.random(in: 1...5, using: &numbers)).map { _ in
            Self.words.randomElement(using: &numbers)!
        }
        let side = Bool.random(using: &numbers) ? \Memory.typed : \Memory.spoken
        steps.append("\(side == \.typed ? "type" : "say") \(words.joined(separator: " "))")
        for first in words.indices {
            for last in words[first...].indices {
                let run = words[first...last]
                let key = run.joined(separator: " ")
                guard !run.contains(where: memory.yours.hides), !memory.yours.hides(key) else { continue }
                switch run.count {
                case 1: memory[keyPath: side].apply(.word(key, written: key, isChosen: false))
                case 2: memory[keyPath: side].apply(.pair(key))
                default: memory[keyPath: side].apply(.phrase(key))
                }
            }
        }
        if !memory.yours.hides("🎉 \(words[0])") { memory.typed.apply(.emoji("🎉 \(words[0])")) }
    }

    /// A keyboard and the app clean their files.
    private mutating func clean() {
        steps.append("clean")
        memory.typed.drop(where: memory.yours.hides)
        memory.spoken.drop(where: memory.yours.hides)
    }

    // MARK: What the user does

    private mutating func correct(_ item: MemoryItem, to text: String) throws {
        let (old, lines) = (memory.yours, lines)
        let isOther = MemoryKey.key(text) != item.key
        // An emoji leaves its old word. That line goes, with what begins with it, and no other.
        let left = item.emoji != nil && isOther ? item.name : nil
        try change("correct \(item.name) to \(text)", leaving: left) {
            try $0.save(item, as: text, isPinned: false)
        }
        let new = memory.yours
        // What was forgotten can only come back as another spelling of something that could be seen, or in a text that
        // the user has just written. Or it has counted for another one before, and no longer does.
        let isTaken = old.entries.contains { $0.was?.contains(MemoryKey.key(text)) == true }
        // Where a mark goes, all goes with it that had this in it.
        let hidden = (new.forgotten == old.forgotten ? lines.union(forgotten) : forgotten).filter(old.hides)
        let back = hidden.filter { !new.hides($0) && old.hides(new.corrected($0)) }
        if !isTaken { report("it comes back", back.filter { new.user(in: $0) == old.user(in: $0) }) }
        guard item.emoji == nil else {
            if let left {
                forgotten.insert(left)
                report("it still stands for it", items(of: memory).filter { $0 == left })
            }
            return
        }
        let wrong = lines.filter { $0 == item.name || item.was.contains($0) }
        report("not corrected", wrong.filter { new.corrected($0) != MemoryKey.key(text) })
    }

    private mutating func forget(_ item: MemoryItem) {
        steps.append("forget \(item.name)")
        let same = lines.filter { memory.yours.corrected($0) == item.name }
        before = (memory.yours, [])
        memory.yours.forget(item)
        forgotten.formUnion([item.name] + item.was)
        // It can still count for something else that the user has corrected.
        report(
            "still counted",
            same.intersection(seen).filter { !memory.yours.contains(memory.yours.corrected($0)) })
        report("still shown", items(of: memory).filter { $0 == item.name })
    }

    /// - Parameter left: what the user no longer wants after this, and nothing that begins with it.
    private mutating func change(
        _ step: String, leaving left: String? = nil, _ edit: (inout Memory) throws -> Void
    ) throws {
        steps.append(step)
        let (old, seen) = (memory.yours, seen)
        try edit(&memory)
        before = (old, seen.intersection(self.seen))
        // Something can only go with what was forgotten before, if it is another spelling of that now.
        let gone = seen.subtracting(self.seen).filter { line in
            !(left.map { "\(old.corrected(line)) ".hasPrefix("\($0) ") } ?? false)
        }
        report("it takes away", gone.filter { !old.hasForgottenPart(of: $0, asIn: memory.yours) })
    }

    private mutating func undo() {
        guard let before else { return }
        steps.append("undo")
        memory.yours = before.yours
        report("Undo has lost", before.seen.subtracting(seen))
        self.before = nil
    }

    private func items(of memory: Memory) -> [String] { memory.items(with: Self.list).map(\.name) }

    // MARK: What has to be right after each step

    private mutating func compare() {
        var uses: [String: Int] = [:]
        for counts in [memory.typed, memory.spoken] {
            let all = [counts.pairs, counts.phrases, counts.emoji].flatMap { $0.map { ($0.key, $0.value) } }
            for (line, use) in all + counts.words.map({ ($0.key, $0.value.use) })
            where !memory.yours.hides(line) {
                uses[memory.yours.corrected(line), default: 0] += use.uses
            }
        }
        items = memory.items(with: Self.list)
        let names = Set(items.map(\.name))
        if names.count < items.count { report("shown twice", items.map(\.name)) }
        let used = items.filter { $0.typed + $0.spoken > 0 }
        report("not the same", Set(used.map(\.name)).symmetricDifference(uses.keys))
        report(
            "wrong number",
            used.filter { !memory.yours.isInItself($0.name) && $0.typed + $0.spoken != uses[$0.name] }
                .map(\.name))
        report("corrected twice", names.filter { memory.yours.corrected($0) != $0 })
        report("shown and forgotten", used.map(\.name).filter { memory.yours.hides($0) })
    }

    private mutating func report(_ problem: String, _ names: some Collection<String>) {
        if !names.isEmpty { problems.append("\(problem): \(names.sorted())") }
    }
}

extension Memory {
    fileprivate static var empty: Memory { try! Memory() }
}

extension YourWords {
    /// The texts of the user in this one.
    fileprivate func user(in text: String) -> Set<String> {
        Set(pieces(of: text).filter(\.isOfUser).map(\.name))
    }

    /// Whether some words of a text are forgotten here, once they are written as in the new one.
    fileprivate func hasForgottenPart(of text: String, asIn new: YourWords) -> Bool {
        [text, new.corrected(text)].contains { text in
            let words = MemoryKey.words(of: text)
            return words.indices.contains { first in
                words[first...].indices.contains { last in
                    hides(new.corrected(words[first...last].joined(separator: " ")))
                }
            }
        }
    }
}
