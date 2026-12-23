import Foundation
import Network
import Synchronization

/// A small web server on this Mac, so that the downloader is tested with the real URLSession.
final class LocalServer: Sendable {
    struct Behavior: Sendable {
        var files: [String: Data] = [:]
        /// Sends this many bytes and then waits, until `slow` is false.
        var pauseAfter: Int?
        /// Answers a request for the rest of a file with this status, like an address that expired.
        var statusForRanges: Int?
        /// Ends the connection halfway through every file.
        var dropsConnections = false
    }

    let behavior: Mutex<Behavior>
    /// The path of each request, with the value of its Range header.
    let requests = Mutex<[String]>([])
    private let listener: NWListener

    init(files: [String: Data]) async throws {
        behavior = Mutex(Behavior(files: files))
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global())
            self?.receive(on: connection, buffer: Data())
        }
        let ready = AsyncStream<Void>.makeStream()
        listener.stateUpdateHandler = { if case .ready = $0 { ready.continuation.finish() } }
        listener.start(queue: .global())
        for await _ in ready.stream {}
    }

    deinit { listener.cancel() }

    var url: URL { URL(string: "http://127.0.0.1:\(listener.port!.rawValue)")! }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, _, _ in
            guard let self, let data else { return connection.cancel() }
            let buffer = buffer + data
            guard buffer.suffix(4) == Data("\r\n\r\n".utf8) else {
                return receive(on: connection, buffer: buffer)
            }
            answer(String(decoding: buffer, as: UTF8.self), on: connection)
        }
    }

    private func answer(_ request: String, on connection: NWConnection) {
        let lines = request.components(separatedBy: "\r\n")
        let path = lines[0].split(separator: " ")[1].dropFirst()
        let range = lines.first { $0.lowercased().hasPrefix("range: bytes=") }
            .flatMap { Int($0.dropFirst("range: bytes=".count).prefix { $0 != "-" }) }
        requests.withLock { $0.append(range.map { "\(path) from \($0)" } ?? String(path)) }
        let behavior = behavior.withLock { $0 }

        func send(_ status: String, _ headers: String, _ body: Data) {
            let head = "HTTP/1.1 \(status)\r\n\(headers)Connection: close\r\n\r\n"
            connection.send(
                content: Data(head.utf8) + body, isComplete: true,
                completion: .contentProcessed { _ in connection.cancel() })
        }
        guard let file = behavior.files[String(path)] else {
            return send("404 Not Found", "Content-Length: 5\r\n", Data("sorry".utf8))
        }
        if range != nil, let status = behavior.statusForRanges {
            return send("\(status) Expired", "Content-Length: 0\r\n", Data())
        }
        let start = range ?? 0
        let body = file.dropFirst(start)
        var headers = "Content-Length: \(body.count)\r\nAccept-Ranges: bytes\r\nETag: \"1\"\r\n"
        if range != nil { headers += "Content-Range: bytes \(start)-\(file.count - 1)/\(file.count)\r\n" }
        let status = range == nil ? "200 OK" : "206 Partial Content"
        if behavior.dropsConnections {
            send(status, headers, body.prefix(body.count / 2))
        } else if let pause = behavior.pauseAfter, body.count > pause {
            // Never sends the rest. The test cancels this request.
            let head = "HTTP/1.1 \(status)\r\n\(headers)\r\n"
            connection.send(
                content: Data(head.utf8) + body.prefix(pause), completion: .contentProcessed { _ in })
        } else {
            send(status, headers, Data(body))
        }
    }
}
