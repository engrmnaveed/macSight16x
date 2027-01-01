// SPDX-License-Identifier: Apache-2.0

import Foundation
import Network
import Synchronization

/// A web server for one test, which only this Mac can reach: it listens on 127.0.0.1 and at no other address. It
/// keeps every request as it came, and answers as the test says.
final class LoopbackServer: Sendable {
    /// One request, with its headers in the order they came.
    struct Request: Sendable, Equatable {
        /// The first line, such as "GET /updates.xml HTTP/1.1".
        let line: String
        /// Each header as it was written, "Name: value".
        let headers: [String]
    }

    /// What the server says to one request.
    struct Answer: Sendable {
        var status = "200 OK"
        var headers: [String] = []
        var body = Data()
        /// The length it claims, where that is not the body's. The connection then stays open and nothing more comes,
        /// so that whoever asked is left waiting.
        var claims: Int?
        /// Send this many MiB from a single reusable buffer before the trickle.
        var blocks = 0
        /// Keep the answer open by sending another byte at this interval.
        var trickle: DispatchTimeInterval?
        /// Withhold the last byte of a real list until the test lets it through.
        var waits = false

        /// No answer at all.
        static let never = Answer(status: "")
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "sight-tests.loopback")
    private let answer: @Sendable (Request) -> Answer
    private let seen = Mutex<[Request]>([])
    private let open = Mutex<[NWConnection]>([])
    private let closed = Mutex(0)
    private let sent = Mutex(0)
    private let refused = Mutex(0)
    private let last = Mutex<(NWConnection, Data)?>(nil)

    func finishAnswer() {
        last.withLock { waiting in
            guard let (connection, byte) = waiting else { return }
            waiting = nil
            connection.send(content: byte, completion: .idempotent)
        }
    }

    /// How many connections came, including any that went away before asking.
    var connections: Int {
        open.withLock { $0.count }
    }

    /// How many clients hung up while the server was still waiting.
    var hangups: Int {
        closed.withLock { $0 }
    }

    /// How many pieces of an unfinished answer have gone out.
    var pieces: Int {
        sent.withLock { $0 }
    }

    /// A write to the unfinished answer failed, even after any room in the socket buffer was used up.
    var failedWrites: Int {
        refused.withLock { $0 }
    }

    /// The address of a file on this server.
    func address(_ path: String) -> URL {
        URL(string: "http://127.0.0.1:\(listener.port?.rawValue ?? 0)/\(path)")! // A test's own fixed text.
    }

    /// Every request until now, in the order they came.
    var requests: [Request] {
        seen.withLock { $0 }
    }

    /// Starts a server and waits until it listens.
    init(answer: @escaping @Sendable (Request) -> Answer) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        parameters.requiredInterfaceType = .loopback
        listener = try NWListener(using: parameters)
        self.answer = answer
        let (states, continuation) = AsyncStream<NWListener.State>.makeStream()
        listener.stateUpdateHandler = { continuation.yield($0) }
        listener.newConnectionHandler = { [weak self] in self?.serve($0) }
        listener.start(queue: queue)
        for await state in states {
            switch state {
            case .ready: return
            case let .failed(error): throw error
            default: continue
            }
        }
    }

    /// Stops listening and closes every connection.
    func stop() {
        listener.cancel()
        open.withLock { connections in
            connections.forEach { $0.forceCancel() }
            connections = []
        }
    }

    private func serve(_ connection: NWConnection) {
        open.withLock { $0.append(connection) }
        connection.start(queue: queue)
        read(connection, after: Data())
    }

    private func read(_ connection: NWConnection, after start: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isOver, error in
            guard let self else { return }
            let all = start + (data ?? Data())
            if let end = all.range(of: Data("\r\n\r\n".utf8)) {
                reply(to: String(bytes: all[..<end.lowerBound], encoding: .utf8) ?? "", on: connection)
            } else if !isOver, error == nil {
                read(connection, after: all)
            }
        }
    }

    private func reply(to head: String, on connection: NWConnection) {
        let lines = head.components(separatedBy: "\r\n")
        let request = Request(line: lines[0], headers: Array(lines.dropFirst()))
        seen.withLock { $0.append(request) }
        var answer = answer(request)
        if answer.waits {
            answer.claims = answer.body.count
            let byte = Data([answer.body.removeLast()])
            last.withLock { $0 = (connection, byte) }
        }
        if answer.status.isEmpty || answer.claims != nil {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1) { [weak self] _, _, over, error in
                if over || error != nil {
                    self?.closed.withLock { $0 += 1 }
                }
            }
        }
        guard !answer.status.isEmpty else { return }
        let fixed = ["Content-Length: \(answer.claims ?? answer.body.count)", "Connection: close"]
        let start = (["HTTP/1.1 \(answer.status)"] + answer.headers + fixed).joined(separator: "\r\n")
        let isWhole = answer.claims == nil
        let blocks = answer.blocks
        let interval = answer.trickle
        connection.send(
            content: Data("\(start)\r\n\r\n".utf8) + answer.body, contentContext: .defaultMessage, isComplete: isWhole,
            completion: .contentProcessed { [weak self] error in
                if !isWhole, error == nil {
                    self?.sendBlocks(blocks, on: connection, then: interval)
                }
            }
        )
    }

    private static let block = Data(repeating: 65, count: 1024 * 1024)

    private func sendBlocks(_ count: Int, on connection: NWConnection, then interval: DispatchTimeInterval?) {
        guard count > 0 else { return sentPiece(on: connection, every: interval) }
        connection.send(content: Self.block, isComplete: false, completion: .contentProcessed { [weak self] error in
            if error == nil {
                self?.sendBlocks(count - 1, on: connection, then: interval)
            }
        })
    }

    private func sentPiece(on connection: NWConnection, every interval: DispatchTimeInterval?) {
        sent.withLock { $0 += 1 }
        guard let interval else { return }
        queue.asyncAfter(deadline: .now() + interval) { [weak self] in
            guard self != nil else { return }
            connection.send(content: Data([65]), completion: .contentProcessed { [weak self] error in
                if error == nil {
                    self?.sentPiece(on: connection, every: interval)
                } else {
                    self?.refused.withLock { $0 += 1 }
                }
            })
        }
    }
}
