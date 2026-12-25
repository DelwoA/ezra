import Accelerate
import CoreML

/// Whisper's view of 30 seconds of sound: how loud each of 80 pitches is, a hundred times a second.
///
/// The same steps as `MelSpectrogram.mlmodelc`, without a third model in memory.
final class SoundFeatures {
    static let window = 480_000
    static let frames = 3_000
    static let bands = 80
    private static let hop = 160
    private static let size = 400
    private static let pitches = size / 2 + 1
    /// Frames worked on together. More would need more memory and save no time.
    private static let block = 100
    /// The quietest value, as in the model that these files came with.
    private static let floor: Float = 0x1p-24

    /// Cosines, then sines, for each sample of a frame: `size` rows of `2 * pitches`, with the Hann window in them.
    private let waves: [Float]
    /// `pitches` rows of `bands`.
    private let filters: [Float]

    private var samples = [Float](repeating: 0, count: (block - 1) * hop + size)
    private var framed = [Float](repeating: 0, count: block * size)
    private var spectrum = [Float](repeating: 0, count: block * 2 * pitches)
    private var power = [Float](repeating: 0, count: block * pitches)
    private var loudness = [Float](repeating: 0, count: block * bands)

    init() {
        waves = Self.makeWaves()
        filters = Self.makeFilters()
    }

    /// - Parameters:
    ///   - sound: only the 30 seconds from `offset` on count. Silence is assumed after its end.
    ///   - features: a Float16 array of [1, 80, 1, 3000].
    func write(_ sound: some Sound, from offset: Int, to features: MLMultiArray) {
        let row = features.strides[1].intValue
        let used = max(0, min(sound.count - offset, Self.window))
        // The first frame that no longer touches the sound. The end of the window is mirrored, so it is never skipped.
        let quiet =
            used == Self.window
            ? Self.frames : min(Self.frames, (used + Self.size / 2 + Self.hop - 1) / Self.hop)
        let floor = log10(Self.floor)
        features.withUnsafeMutableBytes { bytes, _ in
            let out = bytes.bindMemory(to: Float16.self).baseAddress!
            var loudest = floor
            for first in stride(from: 0, to: quiet, by: Self.block) {
                let count = min(Self.block, quiet - first)
                fill(from: sound, offset: offset, used: used, first: first, count: count)
                loudest = max(loudest, measure(count))
                for band in 0..<Self.bands {
                    for frame in 0..<count {
                        out[band * row + first + frame] = Float16(loudness[frame * Self.bands + band])
                    }
                }
            }
            let least = Float16(loudest - 8)
            for band in 0..<Self.bands {
                for frame in 0..<quiet {
                    out[band * row + frame] = (max(out[band * row + frame], least) + 4) / 4
                }
                for frame in quiet..<Self.frames {
                    out[band * row + frame] = (max(Float16(floor), least) + 4) / 4
                }
            }
        }
    }

    /// Reads the sound under some frames and lays the frames side by side. The window is mirrored at both ends.
    private func fill(from sound: some Sound, offset: Int, used: Int, first: Int, count: Int) {
        let start = first * Self.hop - Self.size / 2
        let end = start + (count - 1) * Self.hop + Self.size
        let (from, to) = (max(0, start), min(used, end))
        samples.withUnsafeMutableBufferPointer { samples in
            samples.update(repeating: 0)
            if from < to {
                sound.read(from: offset + from, into: .init(rebasing: samples[(from - start)..<(to - start)]))
            }
            // At least two frames are read together, so what is mirrored has always been read.
            for place in stride(from: start, to: 0, by: 1) {
                samples[place - start] = samples[-place - start]
            }
            for place in stride(from: Self.window, to: end, by: 1) {
                samples[place - start] = samples[2 * (Self.window - 1) - place - start]
            }
            framed.withUnsafeMutableBufferPointer { framed in
                for frame in 0..<count {
                    (framed.baseAddress! + frame * Self.size)
                        .update(from: samples.baseAddress! + frame * Self.hop, count: Self.size)
                }
            }
        }
    }

    /// Fills `loudness` for the frames in `framed` and returns the largest value.
    private func measure(_ count: Int) -> Float {
        let (size, pitches, bands) = (Self.size, Self.pitches, Self.bands)
        vDSP_mmul(
            framed, 1, waves, 1, &spectrum, 1, vDSP_Length(count), vDSP_Length(2 * pitches), vDSP_Length(size)
        )
        spectrum.withUnsafeBufferPointer { spectrum in
            power.withUnsafeMutableBufferPointer { power in
                for frame in 0..<count {
                    let from = spectrum.baseAddress! + frame * 2 * pitches
                    // cos² + sin²
                    vDSP_vmma(
                        from, 1, from, 1, from + pitches, 1, from + pitches, 1,
                        power.baseAddress! + frame * pitches, 1,
                        vDSP_Length(pitches))
                }
            }
        }
        vDSP_mmul(
            power, 1, filters, 1, &loudness, 1, vDSP_Length(count), vDSP_Length(bands), vDSP_Length(pitches))
        var (floor, number, loudest) = (Self.floor, Int32(count * bands), -Float.infinity)
        vDSP_vsadd(loudness, 1, &floor, &loudness, 1, vDSP_Length(count * bands))
        loudness.withUnsafeMutableBufferPointer { vvlog10f($0.baseAddress!, $0.baseAddress!, &number) }
        vDSP_maxv(loudness, 1, &loudest, vDSP_Length(count * bands))
        return loudest
    }

    private static func makeWaves() -> [Float] {
        var waves = [Float](repeating: 0, count: size * 2 * pitches)
        for sample in 0..<size {
            let hann = 0.5 - 0.5 * cos(2 * .pi * Double(sample) / Double(size))
            for pitch in 0..<pitches {
                // The remainder keeps the angle small, and so the sine exact.
                let angle = 2 * .pi * Double(sample * pitch % size) / Double(size)
                waves[sample * 2 * pitches + pitch] = Float(hann * cos(angle))
                waves[sample * 2 * pitches + pitches + pitch] = Float(hann * sin(angle))
            }
        }
        return waves
    }

    /// Slaney's scale, as Whisper was trained with: even steps up to 1000 Hz, then even ratios.
    private static func makeFilters() -> [Float] {
        let step = 200.0 / 3
        let bend = 1_000 / step
        let ratio = log(6.4) / 27
        func hertz(_ mel: Double) -> Double { mel < bend ? mel * step : 1_000 * exp(ratio * (mel - bend)) }
        let top = bend + log(8.0) / ratio
        let edges = (0..<(bands + 2)).map { hertz(top * Double($0) / Double(bands + 1)) }
        var filters = [Float](repeating: 0, count: pitches * bands)
        for band in 0..<bands {
            let (low, middle, high) = (edges[band], edges[band + 1], edges[band + 2])
            for pitch in 0..<pitches {
                let hertz = Double(pitch) * 40
                let height = min((hertz - low) / (middle - low), (high - hertz) / (high - middle))
                filters[pitch * bands + band] = Float(max(0, height) * 2 / (high - low))
            }
        }
        return filters
    }
}
