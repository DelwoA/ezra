/// The tokens of the English models that are not words. Every token from `zeroSeconds` on is a time.
enum Token {
    static let end = 50_256
    static let start = 50_257
    static let noSpeech = 50_361
    static let noTimes = 50_362
    static let zeroSeconds = 50_363
    /// Words, signs and times together.
    static let count = 51_864

    static func isWord(_ token: Int) -> Bool { token < end }
    static func isTime(_ token: Int) -> Bool { token >= zeroSeconds }
    static func time(_ seconds: Double) -> Int { zeroSeconds + Int((seconds / 0.02).rounded()) }
    static func seconds(_ time: Int) -> Double { Double(Float(time - zeroSeconds) * 0.02) }
}
