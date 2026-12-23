// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import S1Shared

/// `hold` (session 3): connections kept open for a fixed number of seconds, each with exact counts, so that three
/// things can be read against them: whether an open connection lives while the filter is replaced, stopped or held;
/// whether the filter's reports say anything of a flow while it is open; and whether the close that comes with no byte
/// counts goes with the end that closes first.
///
/// On the loopback interface it holds sixteen TCP connections to the lab's port, made one after the other, so that
/// their order here is the order of the filter's rows for the lab's port (`LabRows`, which keeps thirty-two). With
/// `--remote` it holds one TLS connection to `LabFixed.systemResolverName` (`RemoteHold`).
enum Hold {
    static let minimumSeconds = 5
    static let maximumSeconds = 300
    static let defaultSeconds = 30
    /// What each end of a loopback connection sends in one exchange.
    static let messageBytes: UInt64 = 1024
    /// How far apart the exchanges of a loopback connection that is not idle are.
    static let loopbackPaceNs: UInt64 = 100 * Nanoseconds.millisecond
    /// How far apart the remote connection's requests are: kept rare, for a public server.
    static let remotePaceNs: UInt64 = 5 * Nanoseconds.second
    /// How long one exchange may take. Longer than a filter is held for in a drill (20 seconds), so that a connection
    /// that waits and then goes on is told from one that is lost.
    static let exchangeTimeoutNs: UInt64 = 30 * Nanoseconds.second
    /// How long all the connections of a run together may take to be made.
    static let connectTimeoutNs: UInt64 = 10 * Nanoseconds.second
    /// How long after the first end's close the other end closes, and how long it waits to see that close.
    static let closeApartNs: UInt64 = 100 * Nanoseconds.millisecond
    static let closeSeenTimeoutNs: UInt64 = 2 * Nanoseconds.second

    /// What one connection is to do.
    struct Shape: Sendable, Equatable {
        var family: Family
        /// Whether it stays idle between a first and a last exchange, or exchanges at the run's pace.
        var idle: Bool
        var firstToClose: HoldEnd
    }

    /// The loopback run's sixteen connections: every family, traffic and closing order, twice, in one fixed order in
    /// which neighbors differ.
    static let shapes: [Shape] = (0 ..< 16).map { index in
        Shape(
            family: index / 4 % 2 == 0 ? .ipv4 : .ipv6,
            idle: index % 2 == 1,
            firstToClose: index / 2 % 2 == 0 ? .client : .server
        )
    }

    /// A run's fixed plan.
    struct Plan: Sendable {
        var seconds: Int
        var durationNs: UInt64
        var paceNs: UInt64
        var exchangeTimeoutNs = Hold.exchangeTimeoutNs
        var connectTimeoutNs = Hold.connectTimeoutNs

        static func make(remote: Bool, seconds: Int) -> Plan {
            let held = min(max(minimumSeconds, seconds), maximumSeconds)
            return Plan(
                seconds: held, durationNs: UInt64(held) * Nanoseconds.second,
                paceNs: remote ? remotePaceNs : loopbackPaceNs
            )
        }

        /// When a connection's exchanges are due, from `startNs`: at the run's pace, or one at each end of the run.
        func schedule(idle: Bool, startNs: UInt64) -> HoldSchedule {
            HoldSchedule(startNs: startNs, durationNs: durationNs, paceNs: idle ? durationNs : paceNs)
        }
    }

    /// Both ends of one loopback connection, in the lab.
    struct Ends: Sendable {
        var client: Int32
        var server: Int32
        /// When both ends were there.
        var madeNs: UInt64

        /// The two ends in the order in which they close.
        func closing(first: HoldEnd) -> (first: Int32, second: Int32) {
            switch first {
            case .client: (client, server)
            case .server: (server, client)
            }
        }
    }

    /// Runs the plan on the loopback interface, to `port` (0 for ports the system picks). Gives nil when the port is
    /// taken, on either family.
    static func run(_ plan: Plan, port: UInt16) async -> HoldRecord? {
        guard let four = LoopbackSocket.bound(.ipv4, .tcp, port: port) else {
            return nil
        }
        defer { close(four.descriptor) }
        guard let six = LoopbackSocket.bound(.ipv6, .tcp, port: port) else {
            return nil
        }
        defer { close(six.descriptor) }
        let made = await onThread {
            let deadline = uptimeNanoseconds() + plan.connectTimeoutNs
            return shapes.map { shape in
                connect(shape.family, to: shape.family == .ipv6 ? six : four, untilNs: deadline)
            }
        }
        let began = ClockReading.now()
        let connections = await withTaskGroup(of: (Int, HoldConnection).self) { group in
            for (index, shape) in shapes.enumerated() {
                group.addTask {
                    guard let ends = made[index] else {
                        let schedule = plan.schedule(idle: shape.idle, startNs: began.uptimeNs)
                        return (index, HoldTally(shape, schedule).record)
                    }
                    return await (index, onThread { keep(ends, shape, plan, startNs: began.uptimeNs) })
                }
            }
            var kept: [(Int, HoldConnection)] = []
            for await one in group {
                kept.append(one)
            }
            return kept.sorted { $0.0 < $1.0 }.map(\.1)
        }
        return HoldRecord(plan, target: .loopback, began: began, connections: connections)
    }

    /// Makes one connection to a listener of the lab's, and takes its other end, by `deadline`; nil when it could not.
    static func connect(
        _ family: Family, to listener: (descriptor: Int32, port: UInt16), untilNs deadline: UInt64
    ) -> Ends? {
        let client = LoopbackSocket.connect(family, .tcp, port: listener.port, untilNs: deadline)
        guard client >= 0 else {
            return nil
        }
        let server = LoopbackSocket.accept(listener.descriptor, untilNs: deadline)
        guard server >= 0 else {
            close(client)
            return nil
        }
        return Ends(client: client, server: server, madeNs: uptimeNanoseconds())
    }

    /// Holds one connection through the plan, from both its ends, then closes them: in the shape's order, the second
    /// 100 ms after it saw the first's close, when the connection lived, and both at once when it did not.
    static func keep(_ ends: Ends, _ shape: Shape, _ plan: Plan, startNs: UInt64) -> HoldConnection {
        let schedule = plan.schedule(idle: shape.idle, startNs: startNs)
        var tally = HoldTally(shape, schedule)
        var ending = LoopbackSocket.Ending.finished
        var due: Int? = 0
        while ending == .finished, let index = due {
            ending = LoopbackSocket.quiet(ends.client, ends.server, untilNs: schedule.dueNs(index))
                ?? exchange(ends, timeoutNs: plan.exchangeTimeoutNs, &tally)
            due = schedule.next(after: index, nowNs: uptimeNanoseconds())
        }
        tally.end(ending, openNs: uptimeNanoseconds() - ends.madeNs)
        let (first, second) = ends.closing(first: shape.firstToClose)
        close(first)
        if ending == .finished {
            let seen = LoopbackSocket.receiving(second, count: 1, untilNs: uptimeNanoseconds() + closeSeenTimeoutNs)
            tally.record.otherEndSawClose = seen.ending == .closedByPeer
            Thread.sleep(forTimeInterval: Double(closeApartNs) / 1e9)
        }
        close(second)
        return tally.record
    }

    /// One exchange: a message from the client to the server, then one back, both within `timeoutNs`. It counts what
    /// each end sent and read, also when the exchange does not finish.
    static func exchange(_ ends: Ends, timeoutNs: UInt64, _ tally: inout HoldTally) -> LoopbackSocket.Ending {
        let began = uptimeNanoseconds()
        let deadline = began + timeoutNs
        let asked = LoopbackSocket.sending(ends.client, count: messageBytes, untilNs: deadline)
        tally.record.clientSentBytes += asked.bytes
        guard asked.ending == .finished else {
            return asked.ending
        }
        let taken = LoopbackSocket.receiving(ends.server, count: messageBytes, untilNs: deadline)
        tally.serverReceived(taken.bytes)
        guard taken.ending == .finished else {
            return taken.ending
        }
        let answered = LoopbackSocket.sending(ends.server, count: messageBytes, untilNs: deadline)
        tally.serverSent(answered.bytes)
        guard answered.ending == .finished else {
            return answered.ending
        }
        let read = LoopbackSocket.receiving(ends.client, count: messageBytes, untilNs: deadline)
        tally.record.clientReceivedBytes += read.bytes
        guard read.ending == .finished else {
            return read.ending
        }
        tally.exchanged(beganNs: began, endedNs: uptimeNanoseconds())
        return .finished
    }
}
