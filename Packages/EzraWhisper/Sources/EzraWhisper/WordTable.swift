import Foundation

/// Turns Whisper's tokens into text. The table is read straight from its file, so it costs next to no memory.
///
///     "EZWT", version, count, offsets [count + 1], bytes
///
/// All numbers are UInt32, little endian. `scripts/update-whisper-words.py` writes the file.
struct WordTable {
    enum TableError: Error { case notATable }

    private static let magic: UInt32 = 0x5457_5A45  // "EZWT"
    private static let version: UInt32 = 1
    private static let header = 12

    let count: Int
    private let data: Data

    /// Of the models that know only English. They all share one.
    static func english() throws -> WordTable {
        guard let file else { throw CocoaError(.fileNoSuchFile) }
        return try WordTable(data: Data(contentsOf: file, options: .alwaysMapped))
    }
    static var file: URL? { Bundle.module.url(forResource: "english", withExtension: "words") }

    init(data: Data) throws {
        guard data.count >= Self.header, Self.number(in: data, at: 0) == Self.magic,
            Self.number(in: data, at: 4) == Self.version
        else { throw TableError.notATable }
        count = Int(Self.number(in: data, at: 8))
        let bytes = Self.header + (count + 1) * 4
        guard data.count >= bytes, data.count == bytes + Int(Self.number(in: data, at: bytes - 4)) else {
            throw TableError.notATable
        }
        self.data = data
    }

    /// The text of the tokens, tidied as Whisper's own tokenizer does it. Tokens without a word are left out.
    func text(of tokens: some Sequence<Int>) -> String {
        let first = Self.header + (count + 1) * 4
        // First the bytes of all of them: one letter can be spread over several tokens.
        var bytes = Data()
        for token in tokens where (0..<count).contains(token) {
            let start = Int(Self.number(in: data, at: Self.header + token * 4))
            let end = Int(Self.number(in: data, at: Self.header + (token + 1) * 4))
            // In a damaged file, this word is missing.
            guard start <= end, first + end <= data.count else { continue }
            bytes.append(data[(first + start)..<(first + end)])
        }
        return Self.tidied(String(decoding: bytes, as: UTF8.self))
    }

    private static let tidying = [
        (" .", "."), (" ?", "?"), (" !", "!"), (" ,", ","), (" ' ", "'"), (" n't", "n't"), (" 'm", "'m"),
        (" 's", "'s"), (" 've", "'ve"), (" 're", "'re"),
    ]

    private static func tidied(_ text: String) -> String {
        tidying.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    private static func number(in data: Data, at offset: Int) -> UInt32 {
        data.withUnsafeBytes {
            UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
        }
    }
}
