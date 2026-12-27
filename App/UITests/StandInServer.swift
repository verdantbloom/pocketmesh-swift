import Foundation
import Network

/// Plays the feedback service on this machine, so that no test reaches the real one.
final class StandInServer: @unchecked Sendable {
    struct Request: Sendable {
        let line: String
        /// Names in lower case.
        let headers: [String: String]
        let body: Data

        var json: [String: Any] { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:] }
    }

    struct NotStarted: Error {}

    private let listener: NWListener
    private let queue = DispatchQueue(label: "stand-in server")
    private let lock = NSLock()
    private var received: [Request] = []

    var port: Int { Int(listener.port?.rawValue ?? 0) }
    var requests: [Request] { lock.withLock { received } }

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        listener = try NWListener(using: parameters)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: self.queue)
            self.read(connection, Data())
        }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 10) == .success, port != 0 else { throw NotStarted() }
    }

    func stop() { listener.cancel() }

    /// Waits for a request with these words in it.
    func request(withText text: String, seconds: Double = 30) -> Request? {
        let end = Date(timeIntervalSinceNow: seconds)
        repeat {
            if let found = requests.first(where: { $0.json["text"] as? String == text }) { return found }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < end
        return nil
    }

    private func read(_ connection: NWConnection, _ earlier: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isDone, error in
            guard let self else { return }
            let all = earlier + (data ?? Data())
            if let request = StandInServer.parse(all) {
                self.lock.withLock { self.received.append(request) }
                let answer = "HTTP/1.1 200 OK\r\nContent-Length: 11\r\nConnection: close\r\n\r\n{\"ok\":true}"
                connection.send(
                    content: Data(answer.utf8), completion: .contentProcessed { _ in connection.cancel() })
            } else if isDone || error != nil {
                connection.cancel()
            } else {
                self.read(connection, all)
            }
        }
    }

    /// Nil while something is missing.
    private static func parse(_ data: Data) -> Request? {
        guard let gap = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: data[..<gap.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let body = Data(data[gap.upperBound...])
        guard body.count >= Int(headers["content-length"] ?? "0") ?? 0 else { return nil }
        return Request(line: lines[0], headers: headers, body: body)
    }
}
