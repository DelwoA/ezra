import CoreML
import Foundation
import Testing

@testable import EzraWhisper

@Suite struct SoundFeaturesTests {
    /// OpenAI's `log_mel_spectrogram`, written down as plainly as it can be. The floor is that of the Core ML models.
    private func reference(_ sound: [Float], from offset: Int = 0) -> [[Double]] {
        let window = 480_000
        let used = min(sound.count - offset, window)
        func sample(_ place: Int) -> Double {
            let place = place < 0 ? -place : place >= window ? 2 * (window - 1) - place : place
            return place < used ? Double(sound[offset + place]) : 0
        }
        func hertz(_ mel: Double) -> Double {
            mel < 15 ? mel * 200 / 3 : 1_000 * exp(log(6.4) / 27 * (mel - 15))
        }
        let top = 15 + log(8.0) / (log(6.4) / 27)
        let edges = (0..<82).map { hertz(top * Double($0) / 81) }
        var logs = [[Double]](repeating: Array(repeating: log10(0x1p-24), count: 80), count: 3_000)
        for frame in 0..<3_000 {
            let samples = (0..<400).map {
                sample(frame * 160 - 200 + $0) * (0.5 - 0.5 * cos(2 * .pi * Double($0) / 400))
            }
            guard samples.contains(where: { $0 != 0 }) else { continue }
            let power = (0...200).map { pitch in
                var (real, imaginary) = (0.0, 0.0)
                for (index, value) in samples.enumerated() {
                    real += value * cos(2 * .pi * Double(index * pitch) / 400)
                    imaginary += value * sin(2 * .pi * Double(index * pitch) / 400)
                }
                return real * real + imaginary * imaginary
            }
            for band in 0..<80 {
                var sum = 0.0
                for pitch in 0...200 {
                    let rise = (Double(pitch) * 40 - edges[band]) / (edges[band + 1] - edges[band])
                    let fall = (edges[band + 2] - Double(pitch) * 40) / (edges[band + 2] - edges[band + 1])
                    sum += max(0, min(rise, fall)) * 2 / (edges[band + 2] - edges[band]) * power[pitch]
                }
                logs[frame][band] = log10(sum + 0x1p-24)
            }
        }
        let loudest = logs.joined().max()!
        return logs.map { $0.map { (max($0, loudest - 8) + 4) / 4 } }
    }

    private func written(_ sound: [Float], from offset: Int = 0) throws -> [[Double]] {
        let features = try MLMultiArray.shared([1, 80, 1, 3_000])
        SoundFeatures().write(sound, from: offset, to: features)
        return values(of: features)
    }

    private func values(of features: MLMultiArray) -> [[Double]] {
        let row = features.strides[1].intValue
        return features.withUnsafeBytes { bytes in
            let bytes = bytes.bindMemory(to: Float16.self)
            return (0..<3_000).map { frame in (0..<80).map { Double(bytes[$0 * row + frame]) } }
        }
    }

    private func tone(_ count: Int) -> [Float] {
        (0..<count).map { Float(0.3 * sin(Double($0) * 0.21) + 0.1 * sin(Double($0 * $0) * 1e-6)) }
    }

    private func largestDifference(_ one: [[Double]], _ other: [[Double]]) -> Double {
        zip(one.joined(), other.joined()).map { abs($0 - $1) }.max()!
    }

    /// Lengths around the places where a frame begins or ends, and a sound shorter than a frame.
    @Test(arguments: [1, 150, 360, 361, 8_000, 8_040, 8_041]) func aShortSoundIsHeardAsWhisperWasTaught(
        count: Int
    ) throws {
        let sound = tone(count)
        #expect(largestDifference(try written(sound), reference(sound)) < 0.002)
    }

    /// The window is mirrored at its end, which only a sound of 30 seconds or more reaches.
    @Test func theEndOfAFullWindowIsHeardAsWhisperWasTaught() throws {
        let sound = [Float](repeating: 0, count: 476_000) + tone(9_000)
        #expect(largestDifference(try written(sound), reference(sound)) < 0.002)
    }

    @Test func aLaterWindowStartsWhereItIsToldTo() throws {
        let sound = [Float](repeating: 0.7, count: 5_000) + tone(3_000)
        #expect(largestDifference(try written(sound, from: 5_000), reference(tone(3_000))) < 0.002)
    }

    @Test func silenceIsEvenlyQuiet() throws {
        let values = try written([])
        #expect(Set(values.joined()).count == 1)
    }
}
