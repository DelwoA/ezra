import CoreML
import Foundation

public enum WhisperError: Error, Equatable {
    /// The files are not the ones this engine was written for.
    case unknownModel
    case noMemory
    /// The model has answered with numbers that are none.
    case noAnswer
}

/// Whisper with as little memory as it can do with, for the keyboard. iOS ends a keyboard that uses more than 77 MB.
///
/// It gives the same text as WhisperKit 1.2.0 with the options in `EzraWhisperKit`: the rules for times, for silence,
/// for text that repeats itself and for the next window are WhisperKit's. Only for models that know English alone.
///
/// Not thread safe: one thread at a time.
public final class Whisper {
    public struct Segment: Equatable, Sendable {
        /// In seconds.
        public var start: Double
        public var end: Double
        public var text: String
    }

    public struct Text: Equatable, Sendable {
        public var text: String
        public var segments: [Segment]
    }

    public enum Care: Sendable {
        /// The final text.
        case full
        /// Words to show while the user still speaks. The next draft or the final text replaces them.
        case draft
    }

    /// Samples in a second.
    static let rate = 16_000
    private static let decoderName = "TextDecoder"
    private static let encoderName = "AudioEncoder"

    private let words: WordTable
    private let features = SoundFeatures()
    private let encoder: MLModel
    private let writer: Writer
    private let loudness: MLMultiArray
    private let heard: MLMultiArray
    private let encoderInput: MLDictionaryFeatureProvider

    /// Lets Core ML prepare a model for this iPhone's chip. It takes about a minute, once for each installation and
    /// version of iOS. Loading does the same, but this holds only one half of the model at a time.
    public static func prepare(_ folder: URL, units: MLComputeUnits = .cpuAndNeuralEngine) throws {
        // The decoder first: it takes seconds, so an early end wastes less.
        for name in [decoderName, encoderName] { _ = try model(name, in: folder, units: units) }
    }

    /// - Parameter folder: holds `AudioEncoder.mlmodelc` and `TextDecoder.mlmodelc`.
    public init(folder: URL, units: MLComputeUnits = .cpuAndNeuralEngine) throws {
        words = try .english()
        let decoder = try Self.model(Self.decoderName, in: folder, units: units)
        guard let shape = decoder.shape(ofInput: "encoder_output_embeds") else {
            throw WhisperError.unknownModel
        }
        heard = try .shared(shape)
        writer = Writer(model: try Decoder(model: decoder, heard: heard))
        encoder = try Self.model(Self.encoderName, in: folder, units: units)
        let bands: [NSNumber] = [1, SoundFeatures.bands as NSNumber, 1, SoundFeatures.frames as NSNumber]
        guard encoder.shape(ofInput: "melspectrogram_features") == bands else {
            throw WhisperError.unknownModel
        }
        loudness = try .shared(bands)
        encoderInput = try MLDictionaryFeatureProvider(dictionary: ["melspectrogram_features": loudness])
    }

    private static func model(_ name: String, in folder: URL, units: MLComputeUnits) throws -> MLModel {
        try autoreleasepool {
            let configuration = MLModelConfiguration()
            configuration.computeUnits = units
            return try MLModel(
                contentsOf: folder.appending(path: "\(name).mlmodelc"), configuration: configuration)
        }
    }

    /// Writes down what is said. Throws `CancellationError` soon after `isCancelled` says so.
    public func text(of sound: some Sound, care: Care, isCancelled: () -> Bool = { false }) throws -> Text {
        var pieces: [Piece] = []
        var start = 0
        var covered = 0
        let seconds = Double(sound.count) / Double(Self.rate)
        // Whisper makes up words for the last bit of a sound, so less than a second at the end is no window of its own.
        while start < sound.count, covered < sound.count || start < sound.count - Self.rate {
            let size = min(SoundFeatures.window, sound.count - start)
            covered = max(covered, start + size)
            try listen(to: sound, from: start)
            let written = try writer.write(care, seconds: seconds, isCancelled: isCancelled)
            let cut = Cut(written, start: start, size: size)
            pieces += cut.pieces
            start += cut.step
        }
        return Text(
            text: words.text(of: pieces.flatMap(\.words)).trimmingCharacters(in: .whitespaces),
            segments: pieces.map { Segment(start: $0.start, end: $0.end, text: words.text(of: $0.words)) })
    }

    private func listen(to sound: some Sound, from start: Int) throws {
        features.write(sound, from: start, to: loudness)
        try autoreleasepool {
            let options = MLPredictionOptions()
            options.outputBackings = ["encoder_output_embeds": heard]
            let output = try encoder.prediction(from: encoderInput, options: options)
            guard let result = output.featureValue(for: "encoder_output_embeds")?.multiArrayValue else {
                throw WhisperError.unknownModel
            }
            // Core ML may use a buffer of its own all the same.
            if result !== heard { try heard.copyRows(of: result) }
        }
    }
}
