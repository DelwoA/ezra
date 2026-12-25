import Accelerate
import CoreML

/// Whisper's writer in Core ML.
///
/// All of its buffers are made once. Core ML hands out a new set of buffers for every token and lets go of them only
/// when a release pool ends, so each step reads them inside its own pool. Without it the memory grows with the text.
final class Decoder: NextToken {
    let context: Int
    var scores: [Float]
    private(set) var attention: [Float16]

    private let model: MLModel
    private let input: MLDictionaryFeatureProvider
    private let token: MLMultiArray
    private let position: MLMultiArray
    private let keys: MLMultiArray
    private let values: MLMultiArray
    private let place: MLMultiArray
    private let hidden: MLMultiArray

    /// - Parameter heard: what the encoder has made of the sound. It may change between two texts.
    init(model: MLModel, heard: MLMultiArray) throws {
        guard let memory = model.shape(ofInput: "key_cache"), memory.count == 4,
            let context = memory.last?.intValue,
            model.shape(ofOutput: "logits")?.last?.intValue == Token.count,
            let moments = model.shape(ofOutput: "alignment_heads_weights")?.last?.intValue
        else { throw WhisperError.unknownModel }
        self.model = model
        self.context = context
        scores = Array(repeating: 0, count: Token.count)
        attention = Array(repeating: 0, count: moments)
        token = try MLMultiArray(shape: [1], dataType: .int32)
        position = try MLMultiArray(shape: [1], dataType: .int32)
        keys = try .shared(memory)
        values = try .shared(memory)
        place = try .shared([1, context as NSNumber])
        hidden = try .shared([1, context as NSNumber])
        input = try MLDictionaryFeatureProvider(dictionary: [
            "input_ids": token, "cache_length": position, "key_cache": keys, "value_cache": values,
            "kv_cache_update_mask": place, "decoder_key_padding_mask": hidden, "encoder_output_embeds": heard,
        ])
    }

    func read(_ next: Int, at index: Int) throws {
        try autoreleasepool {
            token.fill(with: Int32(next))
            position.fill(with: Int32(index))
            place.fill(with: Float16(0))
            place.withUnsafeMutableBytes { bytes, _ in bytes.bindMemory(to: Float16.self)[index] = 1 }
            // Only what has been read may be looked at. What an earlier text left behind stays hidden.
            hidden.withUnsafeMutableBytes { bytes, _ in
                let hidden = bytes.bindMemory(to: Float16.self)
                for other in 0..<context { hidden[other] = other <= index ? 0 : -10_000 }
            }
            let output = try model.prediction(from: input)
            func part(_ name: String) throws -> MLMultiArray {
                guard let part = output.featureValue(for: name)?.multiArrayValue, part.dataType == .float16
                else { throw WhisperError.unknownModel }
                return part
            }
            let logits = try part("logits")
            let looked = try part("alignment_heads_weights")
            guard logits.count == scores.count, looked.count == attention.count else {
                throw WhisperError.unknownModel
            }
            logits.withUnsafeBytes { bytes in
                // The memory can be longer than the array.
                vDSP.convertElements(of: bytes.bindMemory(to: Float16.self)[..<scores.count], to: &scores)
            }
            looked.withUnsafeBytes { bytes in
                attention.withUnsafeMutableBytes { $0.copyMemory(from: .init(rebasing: bytes[..<$0.count])) }
            }
            try keys.setColumn(index, to: part("key_cache_updates"))
            try values.setColumn(index, to: part("value_cache_updates"))
        }
    }
}

extension MLModel {
    func shape(ofInput name: String) -> [NSNumber]? {
        modelDescription.inputDescriptionsByName[name]?.multiArrayConstraint?.shape
    }

    func shape(ofOutput name: String) -> [NSNumber]? {
        modelDescription.outputDescriptionsByName[name]?.multiArrayConstraint?.shape
    }
}

extension MLMultiArray {
    /// An array of Float16 in memory that the Neural Engine reads without a copy of its own.
    static func shared(_ shape: [NSNumber]) throws -> MLMultiArray {
        var buffer: CVPixelBuffer?
        let height = shape.dropLast().reduce(1) { $0 * $1.intValue }
        CVPixelBufferCreate(
            nil, shape.last?.intValue ?? 0, height, kCVPixelFormatType_OneComponent16Half,
            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        guard let buffer else { throw WhisperError.noMemory }
        let array = MLMultiArray(pixelBuffer: buffer, shape: shape)
        array.fill(with: Float16(0))
        return array
    }

    /// Copies another array of the same shape [1, n, 1, m], whose rows may lie further apart in memory.
    func copyRows(of other: MLMultiArray) throws {
        guard shape == other.shape, shape.count == 4, other.dataType == .float16 else {
            throw WhisperError.unknownModel
        }
        let step = other.strides[1].intValue
        let count = shape[3].intValue
        other.withUnsafeBytes { source in
            let source = source.bindMemory(to: Float16.self)
            withUnsafeMutableBytes { target, strides in
                let target = target.bindMemory(to: Float16.self)
                for row in 0..<shape[1].intValue {
                    let place = UnsafeMutableBufferPointer(
                        rebasing: target[(row * strides[1])...].prefix(count))
                    _ = place.update(fromContentsOf: source[(row * step)...].prefix(count))
                }
            }
        }
    }

    fileprivate func fill<Number>(with number: Number) {
        withUnsafeMutableBytes { bytes, _ in bytes.bindMemory(to: Number.self).update(repeating: number) }
    }

    /// Sets the column of an array of [1, n, 1, columns] from one of [1, n, 1, 1].
    func setColumn(_ column: Int, to other: MLMultiArray) throws {
        guard other.shape.count == 4, other.shape[1] == shape[1] else { throw WhisperError.unknownModel }
        let step = other.strides[1].intValue
        other.withUnsafeBytes { source in
            let source = source.bindMemory(to: Float16.self)
            withUnsafeMutableBytes { target, strides in
                let target = target.bindMemory(to: Float16.self)
                for row in 0..<shape[1].intValue {
                    target[row * strides[1] + column * strides[3]] = source[row * step]
                }
            }
        }
    }
}
