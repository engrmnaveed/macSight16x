// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import Synchronization

/// One connection as the lab's server knows it: the truth that the sampler's records are held against.
struct ServedConnection: Sendable, Hashable {
    /// Whose it is: every owner has a port of its own on the server.
    let owner: LabOwner

    /// The connection's number in the lab's books.
    let number: Int

    /// The port the client connected from.
    let clientPort: UInt16

    /// From when the client's socket was surely open: the server had accepted it.
    let accepted: Duration

    /// Until when it surely was: the server was about to answer.
    let answered: Duration

    /// When the server saw that the client had closed it.
    let closed: Duration

    /// The server wrote the whole answer and saw the client close without an error or a timeout.
    var completed = false

    /// How long it was surely open.
    var life: Duration {
        answered - accepted
    }
}

/// The lab's web server, on 127.0.0.1, with one port for each owner. It holds each connection for as long as its
/// request asks, answers, and waits for the client to close. The server decides when a connection ends, so it knows of
/// every moment of its life that the client's socket was open. One thread does all of it.
final class LabServer: Sendable {
    /// The most connections held at once. One more is closed as it comes.
    static let mostHeld = 512

    /// How long a client has to send its request, and to close once it was answered.
    static let patience = Duration.seconds(20)

    private struct State {
        var isStopped = false
        var served: [ServedConnection] = []
        var refused = 0
        var answered = 0
    }

    /// One connection that is open.
    private struct Held {
        let owner: LabOwner
        let clientPort: UInt16
        let accepted: Duration
        var received: [UInt8] = []
        var request: LabRequest?
        var answered: Duration?
        /// When something is to be done about it: the answer once the request is there, and giving up otherwise.
        var due: Duration
    }

    /// The port of each owner.
    let ports: [LabOwner: UInt16]
    let token: UInt32
    private let listeners: [Int32: LabOwner]
    private let clock: LabClock
    private let state = Mutex(State())
    private let isDone = DispatchSemaphore(value: 0)

    /// Listens for these owners and begins to serve.
    init(for owners: [LabOwner], clock: LabClock) throws {
        var ports: [LabOwner: UInt16] = [:]
        var listeners: [Int32: LabOwner] = [:]
        do {
            for owner in owners {
                let (descriptor, port) = try Loopback.listener()
                // One that a client gave up before it was accepted must not make the thread wait for the next one.
                _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL, 0) | O_NONBLOCK)
                listeners[descriptor] = owner
                ports[owner] = port
            }
        } catch {
            listeners.keys.forEach { close($0) }
            throw error
        }
        self.ports = ports
        self.listeners = listeners
        self.clock = clock
        token = UInt32.random(in: .min ... .max)
        let thread = Thread { [self] in
            serve()
            isDone.signal()
        }
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    /// How many connections were answered until now.
    var answered: Int {
        state.withLock(\.answered)
    }

    /// How many were turned away: they were not the lab's, or there were too many.
    var refused: Int {
        state.withLock(\.refused)
    }

    /// The connections that ended since this was last asked.
    func takeServed() -> [ServedConnection] {
        state.withLock { state in
            defer { state.served = [] }
            return state.served
        }
    }

    /// Stops, and closes every connection. It comes back once the thread has ended, in a moment.
    func stop() {
        let wasStopped = state.withLock { state in
            defer { state.isStopped = true }
            return state.isStopped
        }
        if !wasStopped {
            isDone.wait()
        }
    }

    private func serve() {
        var held: [Int32: Held] = [:]
        while !state.withLock(\.isStopped) {
            let now = clock.now
            let next = held.values.map(\.due).min().map { $0 - now } ?? .seconds(1)
            // Rounded up, so that it does not turn without pause in the last part of a millisecond; and never so long
            // that a stop would wait for it.
            let wait = min(max(next, .zero), .milliseconds(50)) / .milliseconds(1)
            var watched = (Array(listeners.keys) + held.keys).map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
            _ = poll(&watched, nfds_t(watched.count), Int32(wait.rounded(.up)))
            for one in watched where one.revents != 0 {
                if let owner = listeners[one.fd] {
                    take(from: one.fd, for: owner, into: &held)
                } else {
                    read(one.fd, in: &held)
                }
            }
            doWhatIsDue(in: &held)
        }
        (Array(held.keys) + listeners.keys).forEach { close($0) }
    }

    private func take(from listener: Int32, for owner: LabOwner, into held: inout [Int32: Held]) {
        guard let (descriptor, port) = Loopback.accept(listener) else { return }
        guard held.count < Self.mostHeld else {
            close(descriptor)
            state.withLock { $0.refused += 1 }
            return
        }
        let now = clock.now
        held[descriptor] = Held(owner: owner, clientPort: port, accepted: now, due: now + Self.patience)
    }

    private func read(_ descriptor: Int32, in held: inout [Int32: Held]) {
        guard var one = held[descriptor] else { return }
        var chunk = [UInt8](repeating: 0, count: LabRequest.byteLimit)
        let count = chunk.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
        guard count > 0 else {
            if count == 0 || errno != EINTR {
                end(descriptor, in: &held, clientClosed: count == 0)
            }
            return
        }
        guard one.request == nil else { return }
        one.received += chunk[..<count]
        switch LabRequest.read(one.received, token: token) {
        case .incomplete:
            break
        case .refused:
            state.withLock { $0.refused += 1 }
            end(descriptor, in: &held)
            return
        case let .request(request):
            one.request = request
            one.due = one.accepted + .milliseconds(request.hold)
        }
        held[descriptor] = one
    }

    /// Answers what was held long enough, and closes what kept the server waiting for too long.
    private func doWhatIsDue(in held: inout [Int32: Held]) {
        for (descriptor, one) in held where one.due <= clock.now {
            guard one.request != nil, one.answered == nil else {
                end(descriptor, in: &held)
                continue
            }
            let now = clock.now
            let sent = LabRequest.answer.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
            guard sent == LabRequest.answer.count else {
                end(descriptor, in: &held)
                continue
            }
            held[descriptor]?.answered = now
            held[descriptor]?.due = now + Self.patience
            shutdown(descriptor, SHUT_WR)
            state.withLock { $0.answered += 1 }
        }
    }

    /// Closes a connection and keeps what is known of it, if it was the lab's. Of one that the client closed before it
    /// was answered, nothing but its beginning is sure.
    private func end(_ descriptor: Int32, in held: inout [Int32: Held], clientClosed: Bool = false) {
        guard let one = held.removeValue(forKey: descriptor) else { return }
        close(descriptor)
        guard let request = one.request else { return }
        let served = ServedConnection(
            owner: one.owner, number: request.number, clientPort: one.clientPort, accepted: one.accepted,
            answered: one.answered ?? one.accepted, closed: clock.now, completed: clientClosed && one.answered != nil
        )
        state.withLock { $0.served.append(served) }
    }
}
