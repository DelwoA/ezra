import Foundation

/// A text file that is searched where it lies. Each line starts with a key, and the lines are sorted by the bytes of
/// their keys. The rest of a line follows after a space. Lines that start with "# " are remarks at the top.
///
/// The keyboard maps its word lists instead of reading them. iOS can then drop and load their pages as it likes, and
/// they do not count towards the memory that a keyboard may use.
struct SortedLines: Sendable {
    private let data: Data
    /// Where the lines after the remarks begin.
    private let start: Int

    init(_ data: Data) {
        self.data = data
        start = data.withUnsafeBytes { bytes in
            var offset = 0
            while offset + 1 < bytes.count, bytes[offset] == UInt8(ascii: "#"),
                bytes[offset + 1] == UInt8(ascii: " ")
            {
                offset = Self.end(of: offset, in: bytes) + 1
            }
            return min(offset, bytes.count)
        }
    }

    /// What follows the key, or nil without such a line.
    func value(for key: String) -> String? {
        let wanted = Array(key.utf8)
        return data.withUnsafeBytes { bytes in
            let line = firstLine(from: wanted, in: bytes)
            guard line < bytes.count else { return nil }
            let end = Self.end(of: line, in: bytes)
            let keyEnd = line + wanted.count
            guard keyEnd < end, bytes[keyEnd] == Self.space, bytes[line..<keyEnd].elementsEqual(wanted) else {
                return nil
            }
            return String(decoding: bytes[(keyEnd + 1)..<end], as: UTF8.self)
        }
    }

    /// Calls back with each line whose key starts like this. The bytes are gone afterwards.
    func forEachLine(startingWith prefix: String, _ body: (UnsafeRawBufferPointer.SubSequence) -> Void) {
        let wanted = Array(prefix.utf8)
        data.withUnsafeBytes { bytes in
            var line = wanted.isEmpty ? start : firstLine(from: wanted, in: bytes)
            while line + wanted.count <= bytes.count, line < bytes.count,
                bytes[line..<(line + wanted.count)].elementsEqual(wanted)
            {
                let end = Self.end(of: line, in: bytes)
                body(bytes[line..<end])
                line = end + 1
            }
        }
    }

    static let space = UInt8(ascii: " ")

    private static func end(of line: Int, in bytes: UnsafeRawBufferPointer) -> Int {
        bytes[line...].firstIndex(of: UInt8(ascii: "\n")) ?? bytes.count
    }

    /// The first line whose key is this one or comes after it. Halves the lines at every step.
    private func firstLine(from key: [UInt8], in bytes: UnsafeRawBufferPointer) -> Int {
        var low = start
        var high = bytes.count
        while low < high {
            var line = low + (high - low) / 2
            while line > low, bytes[line - 1] != UInt8(ascii: "\n") { line -= 1 }
            let end = Self.end(of: line, in: bytes)
            let keyEnd = bytes[line..<end].firstIndex(of: Self.space) ?? end
            if bytes[line..<keyEnd].lexicographicallyPrecedes(key) { low = end + 1 } else { high = line }
        }
        return min(low, bytes.count)
    }
}
