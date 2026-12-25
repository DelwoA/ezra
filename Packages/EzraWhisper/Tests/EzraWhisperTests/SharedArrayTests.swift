import CoreML
import Testing

@testable import EzraWhisper

/// The rows of these arrays lie further apart in memory than they are long. A wrong distance gives garbage, and only an
/// iPhone would show it.
@Suite struct SharedArrayTests {
    /// 0, 1, 2 and so on. Core ML gives both kinds of array: with rows right behind each other, and further apart.
    private func counting(_ shape: [NSNumber], isShared: Bool = false) throws -> MLMultiArray {
        let array = try isShared ? MLMultiArray.shared(shape) : MLMultiArray(shape: shape, dataType: .float16)
        for index in 0..<array.count { array[index] = index as NSNumber }
        return array
    }

    private func numbers(_ array: MLMultiArray) -> [Int] { (0..<array.count).map { array[$0].intValue } }

    @Test(arguments: [false, true]) func rowsAreCopied(isShared: Bool) throws {
        let shared = try MLMultiArray.shared([1, 3, 1, 5])
        #expect(numbers(shared) == Array(repeating: 0, count: 15))
        try shared.copyRows(of: counting([1, 3, 1, 5], isShared: isShared))
        #expect(numbers(shared) == Array(0..<15))
        #expect(throws: WhisperError.unknownModel) { try shared.copyRows(of: counting([1, 5, 1, 3])) }
    }

    @Test(arguments: [false, true]) func oneColumnIsSet(isShared: Bool) throws {
        let shared = try MLMultiArray.shared([1, 3, 1, 4])
        try shared.setColumn(2, to: counting([1, 3, 1, 1], isShared: isShared))
        #expect(numbers(shared) == [0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 2, 0])
        #expect(throws: WhisperError.unknownModel) { try shared.setColumn(0, to: counting([1, 2, 1, 1])) }
    }
}
