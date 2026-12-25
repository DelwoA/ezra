import Foundation

/// Words, pairs or phrases in the order of the alphabet, each once and with a value.
///
/// All letters lie in one piece of memory. A dictionary with as many strings takes three times as much, and a keyboard has
/// little. In order, everything that starts alike lies together, and so it is found without a look at the rest.
struct WordTable<Value: Equatable & Sendable>: Equatable, Sendable {
    private var letters: [UInt8] = []
    /// Where each key ends in `letters`.
    private var ends: [UInt32] = []
    private(set) var values: [Value] = []

    var keys: some Collection<String> { lazy.map(\.key) }

    subscript(key: String) -> Value? {
        let (place, isThere) = Self.withBytes(of: key, find)
        return isThere ? values[place] : nil
    }

    /// The entries whose key starts like this.
    func entries(startingWith start: String) -> SubSequence {
        Self.withBytes(of: start) { start in
            let first = find(start).place
            let end = partition(from: first) { Self.order($0.prefix(start.count), start) > 0 }
            return self[first..<end]
        }
    }

    // MARK: Changes

    /// Before a file is read. An array that grows step by step leaves twice its size behind.
    mutating func reserve(_ count: Int, letters: Int) {
        self.letters.reserveCapacity(letters)
        ends.reserveCapacity(count)
        values.reserveCapacity(count)
    }

    /// - Parameter new: the value of a key that is not there yet, before the change.
    mutating func change(_ key: String, from new: Value, _ change: (inout Value) -> Void) {
        let place = Self.withBytes(of: key) { key in
            let (place, isThere) = find(key)
            if !isThere { insert(key, new, at: place) }
            return place
        }
        change(&values[place])
    }

    /// Adds or replaces an entry. Quick where it comes behind all others, as in a file.
    mutating func set(_ key: UnsafeRawBufferPointer, to value: Value) {
        if let last = ends.indices.last, letters.withUnsafeBytes({ Self.order($0[range(last)], key) }) < 0 {
            return insert(key, value, at: ends.count)
        }
        let (place, isThere) = find(key)
        if isThere { values[place] = value } else { insert(key, value, at: place) }
    }

    private mutating func insert(_ key: UnsafeRawBufferPointer, _ value: Value, at place: Int) {
        guard place < count else {
            letters.append(contentsOf: key)
            ends.append(UInt32(letters.count))
            return values.append(value)
        }
        let start = place == 0 ? 0 : ends[place - 1]
        let length = UInt32(key.count)
        letters.insert(contentsOf: key, at: Int(start))
        ends.insert(start + length, at: place)
        for index in (place + 1)..<ends.endIndex { ends[index] += length }
        values.insert(value, at: place)
    }

    mutating func removeAll(where isUnwanted: (Element) -> Bool) {
        let left = indices.filter { !isUnwanted(self[$0]) }
        if left.count < count { keep(left) }
    }

    /// Makes no strings, as `removeAll` does.
    mutating func removeKeys(where isUnwanted: (UnsafeRawBufferPointer) -> Bool) {
        let left = letters.withUnsafeBytes { letters in
            indices.filter { !isUnwanted(UnsafeRawBufferPointer(rebasing: letters[range($0)])) }
        }
        if left.count < count { keep(left) }
    }

    func hasKey(where isWanted: (UnsafeRawBufferPointer) -> Bool) -> Bool {
        letters.withUnsafeBytes { letters in
            indices.contains { isWanted(UnsafeRawBufferPointer(rebasing: letters[range($0)])) }
        }
    }

    /// Of what is worth the same, the first in the order stays.
    mutating func keepBest(_ most: Int, by worth: (Value) -> Double) {
        guard count > most else { return }
        let worths = values.map(worth)
        keep(indices.sorted { (worths[$0], $1) > (worths[$1], $0) }.prefix(most).sorted())
    }

    /// - Parameter places: in order.
    private mutating func keep(_ places: [Int]) {
        var new = Self()
        for place in places {
            new.letters += letters[range(place)]
            new.ends.append(UInt32(new.letters.count))
            new.values.append(values[place])
        }
        self = new
    }

    // MARK: Places

    private func range(_ place: Int) -> Range<Int> {
        (place == 0 ? 0 : Int(ends[place - 1]))..<Int(ends[place])
    }

    private func find(_ key: UnsafeRawBufferPointer) -> (place: Int, isThere: Bool) {
        let place = partition { Self.order($0, key) >= 0 }
        return (place, place < count && letters.withUnsafeBytes { Self.order($0[range(place)], key) } == 0)
    }

    /// The first place whose key is behind something. All keys after it have to be behind it too.
    private func partition(from start: Int = 0, _ isBehind: (Slice<UnsafeRawBufferPointer>) -> Bool) -> Int {
        letters.withUnsafeBytes { letters in
            var (first, end) = (start, count)
            while first < end {
                let middle = (first + end) / 2
                if isBehind(letters[range(middle)]) { end = middle } else { first = middle + 1 }
            }
            return first
        }
    }

    /// Below 0 if the first one comes first. For texts in the one form that `MemoryKey` makes, this is the order of
    /// `String`.
    private static func order(_ first: Slice<UnsafeRawBufferPointer>, _ second: UnsafeRawBufferPointer) -> Int
    {
        let first = UnsafeRawBufferPointer(rebasing: first)
        let common = Swift.min(first.count, second.count)
        guard common > 0, let start = first.baseAddress, let other = second.baseAddress else {
            return first.count - second.count
        }
        let order = Int(memcmp(start, other, common))
        return order != 0 ? order : first.count - second.count
    }

    private static func withBytes<Result>(of text: String, _ body: (UnsafeRawBufferPointer) -> Result)
        -> Result
    {
        var text = text
        return text.withUTF8 { body(UnsafeRawBufferPointer($0)) }
    }
}

extension WordTable: RandomAccessCollection {
    typealias Element = (key: String, value: Value)

    var startIndex: Int { 0 }
    var endIndex: Int { ends.count }
    subscript(place: Int) -> Element {
        (String(decoding: letters[range(place)], as: UTF8.self), values[place])
    }
}
