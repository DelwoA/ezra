/// The codes of what was seen once, and the thousand in which that was. Sorted numbers, because a dictionary takes four
/// times as much, and the keyboard has little.
struct CodeTable: Equatable, Sendable {
    /// The code in the upper half, the thousand in the lower one. No code is there twice.
    private var entries: [UInt64] = []

    var count: Int { entries.count }
    var isEmpty: Bool { entries.isEmpty }

    /// The codes of each thousand, both in order.
    var byThousand: [(last: Int, codes: [UInt32])] {
        Dictionary(grouping: entries, by: Self.last).sorted { $0.key < $1.key }
            .map { ($0.key, $0.value.map { UInt32($0 >> 32) }) }
    }

    /// The thousand of a code. Nil if it is not there.
    subscript(code: UInt32) -> Int? {
        get {
            let place = place(of: code)
            return isThere(code, at: place) ? Self.last(entries[place]) : nil
        }
        set {
            let place = place(of: code)
            if isThere(code, at: place) { entries.remove(at: place) }
            guard let newValue else { return }
            entries.insert(Self.entry(code, last: newValue), at: place)
        }
    }

    /// For reading a file, where the codes come in no useful order. Nothing is found until `sort` has put them into it.
    mutating func append(_ code: UInt32, last: Int) { entries.append(Self.entry(code, last: last)) }

    mutating func sort() {
        entries.sort()
        // Of a code that was there twice, the last use counts.
        var new: [UInt64] = []
        new.reserveCapacity(count)
        for entry in entries {
            if let last = new.last, last >> 32 == entry >> 32 { new.removeLast() }
            new.append(entry)
        }
        entries = new
    }

    /// Drops what is older than this thousand.
    mutating func removeAll(before oldest: Int) { entries.removeAll { Self.last($0) < oldest } }

    mutating func keepYoungest(_ most: Int) {
        guard count > most else { return }
        entries.sort { (Self.last($0), $1) > (Self.last($1), $0) }
        entries.removeLast(count - most)
        entries.sort()
    }

    private static func entry(_ code: UInt32, last: Int) -> UInt64 {
        UInt64(code) << 32 | UInt64(UInt32(clamping: last))
    }

    private static func last(_ entry: UInt64) -> Int { Int(UInt32(truncatingIfNeeded: entry)) }

    private func isThere(_ code: UInt32, at place: Int) -> Bool {
        place < entries.count && entries[place] >> 32 == code
    }

    /// Where the code is, or where it would have to be.
    private func place(of code: UInt32) -> Int {
        var (low, high) = (0, entries.count)
        while low < high {
            let middle = (low + high) / 2
            if entries[middle] >> 32 < code { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
