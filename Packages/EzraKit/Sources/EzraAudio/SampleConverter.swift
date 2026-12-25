import AVFAudio

public enum AudioError: Error, Equatable {
    /// There is no usable microphone, or iOS did not start it.
    case microphoneUnavailable
    case unsupportedFormat
    /// A call, Siri or another app took the microphone, or the microphone was disconnected.
    case interrupted
    /// Only in the keyboard: the user has not allowed the microphone.
    case microphoneDenied
    /// The same: a call or another app has it.
    case microphoneInUse
    /// The same: iOS gives a keyboard none at all, as in Lockdown Mode.
    case microphoneBlocked
}

/// Converts audio of any rate and channel count to 16 kHz mono. It keeps state between calls, so pieces of
/// one recording must go through one converter, in order.
public struct SampleConverter: Sendable {
    private let converter: AVAudioConverter
    private let input: AVAudioFormat
    private let output: AVAudioFormat

    public init(sampleRate: Double) throws(AudioError) {
        guard sampleRate > 0,
            let input = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
            let output = AVAudioFormat(
                standardFormatWithSampleRate: Double(PCM16kMono.sampleRate), channels: 1),
            let converter = AVAudioConverter(from: input, to: output)
        else { throw .unsupportedFormat }
        self.converter = converter
        self.input = input
        self.output = output
    }

    /// Mixes the channels into one and resamples them.
    public func convert(_ buffer: AVAudioPCMBuffer) throws(AudioError) -> [Float] {
        guard let channels = buffer.floatChannelData, buffer.format.sampleRate == input.sampleRate else {
            throw .unsupportedFormat
        }
        let frames = Int(buffer.frameLength)
        let count = Int(buffer.format.channelCount)
        guard frames > 0 else { return [] }
        let isInterleaved = buffer.format.isInterleaved
        let mono = (0..<frames).map { frame in
            (0..<count).reduce(Float(0)) { sum, channel in
                sum + (isInterleaved ? channels[0][frame * count + channel] : channels[channel][frame])
            } / Float(count)
        }
        return try convert(mono)
    }

    public func convert(_ mono: [Float]) throws(AudioError) -> [Float] {
        guard !mono.isEmpty else { return [] }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(mono.count)),
            let samples = buffer.floatChannelData?[0]
        else { throw .unsupportedFormat }
        samples.update(from: mono, count: mono.count)
        buffer.frameLength = AVAudioFrameCount(mono.count)
        return try run(buffer, whenEmpty: .noDataNow)
    }

    /// The last samples, which the resampler held back. Call once, at the end.
    public func finish() throws(AudioError) -> [Float] {
        try run(nil, whenEmpty: .endOfStream)
    }

    private func run(
        _ buffer: AVAudioPCMBuffer?, whenEmpty: AVAudioConverterInputStatus
    ) throws(AudioError) -> [Float] {
        let frames = Double(buffer?.frameLength ?? 0) * output.sampleRate / input.sampleRate
        // Room for what the resampler held back earlier.
        guard
            let result = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: AVAudioFrameCount(frames) + 1_024)
        else { throw .unsupportedFormat }
        var next = buffer
        var error: NSError?
        let status = converter.convert(to: result, error: &error) { _, status in
            defer { next = nil }
            status.pointee = next == nil ? whenEmpty : .haveData
            return next
        }
        guard status != .error, let samples = result.floatChannelData?[0] else { throw .unsupportedFormat }
        return Array(UnsafeBufferPointer(start: samples, count: Int(result.frameLength)))
    }
}
