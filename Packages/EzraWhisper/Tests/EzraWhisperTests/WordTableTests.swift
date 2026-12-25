import Foundation
import Testing

@testable import EzraWhisper

@Suite struct WordTableTests {
    @Test func tokensBecomeText() throws {
        let table = try WordTable.english()
        #expect(table.count == 50_257)
        #expect(table.text(of: [15_496, 995, 0]) == "Hello world!")
    }

    /// The thumb is spread over two tokens, and neither of them is a letter alone.
    @Test func aLetterInTwoTokensStaysWhole() throws {
        #expect(try WordTable.english().text(of: [19_945, 2_634, 50_169, 235]) == " café 👍")
    }

    @Test func signsAndTimesAreNoText() throws {
        let tokens = [Token.start, Token.zeroSeconds, 15_496, Token.time(1), Token.end, -1, 60_000]
        #expect(try WordTable.english().text(of: tokens) == "Hello")
    }

    @Test func spacesBeforeSignsGo() throws {
        // "Hello", " .", " '", "s" as Whisper sometimes writes them.
        #expect(try WordTable.english().text(of: [15_496, 764]) == "Hello.")
        #expect(try WordTable.english().text(of: [15_496, 705, 82]) == "Hello's")
    }

    /// A file that was cut off or changed must not be read beyond its end.
    @Test func aDamagedFileIsRefused() throws {
        let url = try #require(WordTable.file)
        let file = try Data(contentsOf: url)
        var newer = file
        newer[4] = 2
        for damaged in [
            Data(), file.prefix(11), file.prefix(5_000), file.dropLast(), Data(file.dropFirst()), newer,
        ] {
            #expect(throws: WordTable.TableError.self) { try WordTable(data: Data(damaged)) }
        }
        // The word between two offsets of which one is wrong is missing. The others are there.
        for wrong in [Data([255, 255, 255, 255]), Data([0, 0, 0, 0])] {
            var file = file
            file.replaceSubrange((12 + 996 * 4)..<(12 + 997 * 4), with: wrong)
            #expect(try WordTable(data: file).text(of: [15_496, 995, 0]) == "Hello!")
        }
    }
}
