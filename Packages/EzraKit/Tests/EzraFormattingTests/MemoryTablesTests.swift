import Testing

@testable import EzraFormatting

/// The tables that take less memory than a dictionary. They have to answer like one.
@Suite struct MemoryTablesTests {
    private static let letters = ["a", "b", "z", "'", " ", "é", "ක", "\u{0DCA}\u{200D}\u{0DBB}"]

    private static func key() -> String {
        (0..<Int.random(in: 1...4)).map { _ in letters.randomElement()! }.joined()
    }

    /// Catches a key that is found under another one, or not at all, after others came in before it or went.
    @Test func wordsAreFoundWhateverHappens() {
        var (table, model) = (WordTable<Int>(), [String: Int]())
        for step in 0..<1_000 {
            let key = Self.key()
            switch step % 3 {
            case 0:
                table.change(key, from: 5) { $0 += 1 }
                model[key, default: 5] += 1
            default:
                var bytes = key
                bytes.withUTF8 { table.set(UnsafeRawBufferPointer($0), to: step) }
                model[key] = step
            }
            if step.isMultiple(of: 200) {
                table.removeAll { $0.value.isMultiple(of: 7) }
                model = model.filter { !$0.value.isMultiple(of: 7) }
            }
            #expect(table[key] == model[key])
            #expect(table.count == model.count)
        }
        #expect(Array(table.keys) == model.keys.sorted())
        #expect(table.allSatisfy { model[$0.key] == $0.value })
        for start in Self.letters + ["ab", "zz", "a ක", "", "y"] {
            let found = table.entries(startingWith: start).map(\.key)
            #expect(found == model.keys.filter { $0.utf8.starts(with: start.utf8) }.sorted(), "\(start)")
        }
    }

    /// Catches the wrong ones being dropped from what is too much.
    @Test func theBestWordsStay() {
        var table = WordTable<Int>()
        for (key, value) in [("d", 3), ("a", 1), ("c", 3), ("b", 9), ("e", 3)] {
            table.change(key, from: 0) { $0 = value }
        }
        table.keepBest(5) { Double($0) }
        #expect(table.count == 5)
        table.keepBest(3) { Double($0) }
        #expect(Array(table.keys) == ["b", "c", "d"] && table["b"] == 9 && table["a"] == nil)
    }

    /// Catches a code that is lost, that counts twice, or that has the age of another one.
    @Test func codesAreFoundWhateverHappens() {
        var (table, model) = (CodeTable(), [UInt32: Int]())
        for step in 0..<1_000 {
            let code = UInt32.random(in: 0..<300) &* 0x0100_0193
            table[code] = step.isMultiple(of: 3) ? nil : step / 50
            model[code] = step.isMultiple(of: 3) ? nil : step / 50
            #expect(table[code] == model[code] && table.count == model.count)
        }
        table.removeAll(before: 12)
        model = model.filter { $0.value >= 12 }
        #expect(table.count == model.count && model.allSatisfy { table[$0.key] == $0.value })
        let lines = table.byThousand
        #expect(lines.map(\.last) == Set(model.values).sorted())
        #expect(lines.allSatisfy { line in line.codes == line.codes.sorted() })

        // As a file has them: by age, and a damaged one twice.
        var read = CodeTable()
        for line in lines { for code in line.codes { read.append(code, last: line.last) } }
        read.append(lines[0].codes[0], last: 0)
        read.sort()
        #expect(read == table)
        read.keepYoungest(20)
        #expect(read.count == 20)
        #expect(read.byThousand.map(\.last).min()! >= model.values.sorted().suffix(20).first!)
    }
}
