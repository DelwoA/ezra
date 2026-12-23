/// Something that delivers audio: the microphone, or a fixture in tests and the Simulator.
public protocol AudioSource: Sendable {
    /// Starts and returns 16 kHz mono samples in pieces, until `stop` or a failure.
    /// A source delivers one recording at a time.
    func start() throws -> AsyncThrowingStream<[Float], any Error>

    /// Ends the stream after the last samples. Does nothing if the source is not running.
    func stop()
}
