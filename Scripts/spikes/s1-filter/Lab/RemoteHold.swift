// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import Network
@testable import S1Shared
import Synchronization

/// `hold --remote`: one TLS connection to `LabFixed.systemResolverName`, kept open with one small request every five
/// seconds, so that session 3 can see whether a connection on a real network interface lives while the filter is
/// replaced, stopped or held.
///
/// The request is `HEAD /`, whose reply has no body. Of the reply the lab looks only for the empty line that ends it
/// and counts the bytes: nothing of it is kept or printed. The server may close the connection for reasons of its own
/// (a limit on requests, or on time): a run with nothing done to the filter says how long it lets one live.
struct RemoteHold: Sendable {
    /// What is sent each time: the fixed host and nothing about the Mac, the lab or the person.
    static let request = "HEAD / HTTP/1.1\r\nHost: \(LabFixed.systemResolverName)\r\n\r\n"

    let plan: Hold.Plan
    let connector: NetworkConnector

    /// The run the lab makes, to its one fixed name.
    static func run(seconds: Int) async -> HoldRecord {
        let connector = NetworkConnector.remote(LabFixed.systemResolverName) { .tls }
        return await RemoteHold(plan: .make(remote: true, seconds: seconds), connector: connector).run()
    }

    /// Connects, makes an exchange whenever one is due, and closes the connection.
    func run() async -> HoldRecord {
        let connection = NWConnection(to: connector.endpoint, using: connector.parameters())
        defer { connection.cancel() }
        let connected = await connect(connection)
        let made = uptimeNanoseconds()
        let began = ClockReading.now()
        let schedule = plan.schedule(idle: false, startNs: began.uptimeNs)
        var tally = HoldTally(remote: schedule)
        guard connected == .finished else {
            if case let .failed(number) = connected {
                tally.record.errorCode = number
            }
            return HoldRecord(plan, target: .remote, began: began, connections: [tally.record])
        }
        var ending = LoopbackSocket.Ending.finished
        var due: Int? = 0
        while ending == .finished, let index = due {
            await onThread { SystemClock().sleep(untilNs: schedule.dueNs(index)) }
            ending = await exchange(connection, &tally)
            due = schedule.next(after: index, nowNs: uptimeNanoseconds())
        }
        tally.end(ending, openNs: uptimeNanoseconds() - made)
        return HoldRecord(plan, target: .remote, began: began, connections: [tally.record])
    }

    private func connect(_ connection: NWConnection) async -> LoopbackSocket.Ending {
        await withCheckedContinuation { continuation in
            let once = Once()
            let finish: @Sendable (LoopbackSocket.Ending) -> Void = { ending in
                if once.claim() {
                    continuation.resume(returning: ending)
                }
            }
            connection.stateUpdateHandler = { @Sendable state in
                switch state {
                case .ready: finish(.finished)
                case let .waiting(error), let .failed(error): finish(.failed(error.number))
                case .cancelled: finish(.closedByPeer)
                default: break
                }
            }
            connection.start(queue: connector.queue)
            connector.queue.asyncAfter(deadline: .now() + .nanoseconds(Int(clamping: Hold.connectTimeoutNs))) {
                finish(.timedOut)
            }
        }
    }

    /// One request and its whole reply, within the plan's time limit.
    private func exchange(_ connection: NWConnection, _ tally: inout HoldTally) async -> LoopbackSocket.Ending {
        let began = uptimeNanoseconds()
        let request = Data(Self.request.utf8)
        let reply = Mutex(ReplyReader())
        let sent = Mutex(false)
        let ending: LoopbackSocket.Ending = await withCheckedContinuation { continuation in
            let once = Once()
            let finish: @Sendable (LoopbackSocket.Ending) -> Void = { ending in
                if once.claim() {
                    continuation.resume(returning: ending)
                }
            }
            connector.queue.asyncAfter(deadline: .now() + .nanoseconds(Int(clamping: plan.exchangeTimeoutNs))) {
                finish(.timedOut)
            }
            connection.send(content: request, completion: .contentProcessed { error in
                if let error {
                    finish(.failed(error.number))
                } else {
                    sent.withLock { $0 = true }
                }
            })
            read(connection, into: { bytes in reply.withLock { $0.take(bytes) } }, finish)
        }
        if sent.withLock({ $0 }) {
            tally.record.clientSentBytes += UInt64(request.count)
        }
        tally.record.clientReceivedBytes += reply.withLock { $0.count }
        if ending == .finished {
            tally.exchanged(beganNs: began, endedNs: uptimeNanoseconds())
        }
        return ending
    }

    /// Reads until `take` has the whole reply, the connection ends or the reply is too long, then calls `finish`.
    private func read(
        _ connection: NWConnection,
        into take: @escaping @Sendable (Data) -> ReplyReader.Step,
        _ finish: @escaping @Sendable (LoopbackSocket.Ending) -> Void
    ) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, isComplete, error in
            switch data.map(take) ?? .more {
            case .whole:
                finish(.finished)
            case .tooLong:
                finish(.failed(EMSGSIZE))
            case .more:
                if let error {
                    finish(.failed(error.number))
                } else if isComplete {
                    finish(.closedByPeer)
                } else {
                    read(connection, into: take, finish)
                }
            }
        }
    }
}

/// Finds the end of an HTTP reply with no body, the first empty line, and counts what it is given. It keeps none of
/// it: only how much of the mark (CR LF CR LF) it has seen so far, so the reply may come in any pieces.
struct ReplyReader: Sendable {
    enum Step: Sendable, Equatable {
        case more, whole, tooLong
    }

    /// The most bytes a reply may take.
    static let limit = 16384
    private static let mark: [UInt8] = [13, 10, 13, 10]

    /// The bytes given so far.
    private(set) var count: UInt64 = 0
    private var matched = 0

    mutating func take(_ bytes: some Sequence<UInt8>) -> Step {
        for byte in bytes {
            count += 1
            if matched < Self.mark.count {
                if byte == Self.mark[matched] {
                    matched += 1
                } else {
                    matched = byte == Self.mark[0] ? 1 : 0
                }
            }
        }
        if matched == Self.mark.count {
            return .whole
        }
        return count >= Self.limit ? .tooLong : .more
    }
}
