/// Sound at 16 kHz that is read a piece at a time, so that a long dictation never is in memory as a whole.
public protocol Sound {
    /// In samples.
    var count: Int { get }
    /// Writes the samples from `start` on. The range is always inside the sound.
    func read(from start: Int, into samples: UnsafeMutableBufferPointer<Float>)
}

extension Array: Sound where Element == Float {
    public func read(from start: Int, into samples: UnsafeMutableBufferPointer<Float>) {
        withUnsafeBufferPointer { sound in
            _ = samples.update(fromContentsOf: sound[start..<(start + samples.count)])
        }
    }
}
