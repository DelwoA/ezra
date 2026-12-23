import Dispatch
import notify

/// A system-wide signal that means "read the files again". It carries no data, and a suspended process
/// misses it, so the files are always the source of truth.
public struct DarwinNotification: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        /// Keyboard to host: the intent or a receipt changed.
        case intentChanged = "intent"
        /// Host to keyboard: the status or a result changed.
        case statusChanged = "status"
        /// Keyboard to host: are you running?
        case probe
    }

    public struct RegistrationError: Error {
        public let code: UInt32
    }

    let name: String

    public init(_ kind: Kind, appGroupID: String) {
        name = "\(appGroupID).ipc.\(kind.rawValue)"
    }

    public func post() {
        notify_post(name)
    }

    /// Listening starts before this returns. Signals that arrive while the reader is busy are merged into
    /// one, which is enough because each one only means "read again". Ending the loop stops listening.
    public func signals() throws(RegistrationError) -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: Void.self, bufferingPolicy: .bufferingNewest(1))
        var token: Int32 = NOTIFY_TOKEN_INVALID
        let code = notify_register_dispatch(name, &token, .global(qos: .userInitiated)) { _ in
            continuation.yield()
        }
        guard code == UInt32(NOTIFY_STATUS_OK) else { throw RegistrationError(code: code) }
        let registered = token
        continuation.onTermination = { _ in notify_cancel(registered) }
        return stream
    }
}
