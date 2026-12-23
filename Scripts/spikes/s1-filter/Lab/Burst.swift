// SPDX-License-Identifier: Apache-2.0

import Darwin
import Network
@testable import S1Shared
import Synchronization

/// `burst`: short connections at a fixed rate for a fixed number of seconds, each made and closed again, counted by the
/// second of the plan it was started in. On the loopback interface to the lab's own server, or with `--remote` to
/// `LabFixed.systemResolverName` on `LabFixed.remotePort`, at a rate kept low for a public server. Steps 3.6 and
/// 3.7 of the runbook run it while the filter is ended or stopped, and read the seconds in which connections failed.
enum Burst {
    static let loopbackPerSecond = 50
    static let remotePerSecond = 2
    static let loopbackTimeoutNs: UInt64 = 2 * Nanoseconds.second
    static let remoteTimeoutNs: UInt64 = 5 * Nanoseconds.second
    /// The longest a burst may be asked to run, and how long it runs when not asked.
    static let maximumSeconds = 300
    static let defaultSeconds = 30
    /// Connections open at once beyond which a due connection is not started (counted as `notStarted`).
    static let inFlightLimit = 256
    /// How often the end of a burst looks again for connections still open.
    static let settleStepNs: UInt64 = 10 * Nanoseconds.millisecond

    /// A burst's fixed plan.
    struct Plan: Sendable {
        var target: BurstTarget
        var perSecond: Int
        var seconds: Int
        var timeoutNs: UInt64

        static func make(remote: Bool, seconds: Int) -> Plan {
            Plan(
                target: remote ? .remote : .loopback,
                perSecond: remote ? remotePerSecond : loopbackPerSecond,
                seconds: min(max(1, seconds), maximumSeconds),
                timeoutNs: remote ? remoteTimeoutNs : loopbackTimeoutNs
            )
        }
    }

    /// Runs the plan: starts each connection when it is due, then waits for the last ones by a fixed bound.
    static func run(_ plan: Plan, connector: some Connector, clock: some LabClock) -> BurstRecord {
        let tally = BurstTally(seconds: plan.seconds)
        let pacer = Pacer(startNs: clock.nowNs() + settleStepNs, perSecond: plan.perSecond)
        let planned = plan.perSecond * plan.seconds
        for index in 0 ..< planned {
            clock.sleep(untilNs: pacer.dueNs(index))
            let second = pacer.second(of: index)
            guard tally.begin(second: second) else {
                continue
            }
            connector.start(timeoutNs: plan.timeoutNs) { outcome, elapsedNs in
                tally.end(second: second, outcome: outcome, elapsedNs: elapsedNs)
            }
        }
        let last = pacer.dueNs(planned) + plan.timeoutNs + Nanoseconds.second
        while tally.inFlight > 0, clock.nowNs() < last {
            clock.sleep(untilNs: min(clock.nowNs() + settleStepNs, last))
        }
        var record = tally.record(planned: planned)
        record.target = plan.target
        record.ratePerSecond = plan.perSecond
        record.seconds = plan.seconds
        record.timeoutMs = Nanoseconds.asMilliseconds(plan.timeoutNs)
        return record
    }

    /// Starts one connection and calls `done` once, with how it ended and how long it took.
    protocol Connector: Sendable {
        func start(timeoutNs: UInt64, done: @escaping @Sendable (ConnectOutcome, UInt64) -> Void)
    }
}

/// The counts of a burst, shared by the pacing thread and the connections' handlers.
final class BurstTally: Sendable {
    private struct Counts {
        var record = BurstRecord(target: .loopback, ratePerSecond: 0, seconds: 0, timeoutMs: 0)
        var histogram = Log2Histogram()
        var inFlight = 0
    }

    private let counts: Mutex<Counts>

    init(seconds: Int) {
        var initial = Counts()
        initial.record.bySecond = (0 ..< seconds).map { BurstSecond(second: $0) }
        counts = Mutex(initial)
    }

    var inFlight: Int {
        counts.withLock { $0.inFlight }
    }

    /// Counts a connection as started in `second`, or as not started when too many are open.
    func begin(second: Int) -> Bool {
        counts.withLock { counts in
            guard counts.inFlight < Burst.inFlightLimit, counts.record.bySecond.indices.contains(second) else {
                counts.record.notStarted += 1
                return false
            }
            counts.inFlight += 1
            counts.record.started += 1
            counts.record.bySecond[second].started += 1
            return true
        }
    }

    func end(second: Int, outcome: ConnectOutcome, elapsedNs: UInt64) {
        counts.withLock { counts in
            counts.inFlight -= 1
            switch outcome {
            case .ready:
                counts.record.succeeded += 1
                counts.record.bySecond[second].succeeded += 1
                counts.histogram.record(elapsedNs)
            case .timedOut:
                counts.record.timedOut += 1
                counts.record.bySecond[second].timedOut += 1
            case .failed, .notResolved:
                counts.record.failed += 1
                counts.record.bySecond[second].failed += 1
            }
            counts.record.bySecond[second].largestNs = max(counts.record.bySecond[second].largestNs, elapsedNs)
        }
    }

    func record(planned: Int) -> BurstRecord {
        counts.withLock { counts in
            var record = counts.record
            record.planned = planned
            record.unfinished = counts.inFlight
            record.latency = counts.histogram.record
            return record
        }
    }
}

/// Connections made with Network's `NWConnection`, by name or to an address, with no data sent.
struct NetworkConnector: Burst.Connector {
    let endpoint: NWEndpoint
    let parameters: @Sendable () -> NWParameters
    let queue: DispatchQueue

    /// The lab's own server on 127.0.0.1.
    static func loopback(port: UInt16) -> NetworkConnector {
        NetworkConnector(
            endpoint: .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(integerLiteral: port)),
            parameters: { .tcp },
            queue: DispatchQueue(label: "s1-lab.connections")
        )
    }

    /// A fixed name of `LabFixed`, on `LabFixed.remotePort`.
    static func remote(
        _ name: String,
        parameters: @escaping @Sendable () -> NWParameters = { .tcp }
    ) -> NetworkConnector {
        NetworkConnector(
            endpoint: .hostPort(
                host: NWEndpoint.Host(name),
                port: NWEndpoint.Port(integerLiteral: LabFixed.remotePort)
            ),
            parameters: parameters,
            queue: DispatchQueue(label: "s1-lab.connections")
        )
    }

    func start(timeoutNs: UInt64, done: @escaping @Sendable (ConnectOutcome, UInt64) -> Void) {
        let connection = NWConnection(to: endpoint, using: parameters())
        let began = uptimeNanoseconds()
        let once = Once()
        let finish: @Sendable (ConnectOutcome) -> Void = { outcome in
            guard once.claim() else {
                return
            }
            connection.cancel()
            done(outcome, uptimeNanoseconds() - began)
        }
        connection.stateUpdateHandler = { @Sendable state in
            switch state {
            case .ready:
                finish(.ready)
            case let .waiting(error), let .failed(error):
                finish(error.isNameResolution ? .notResolved : .failed)
            default:
                break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + .nanoseconds(Int(clamping: timeoutNs))) { finish(.timedOut) }
    }
}

extension NWError {
    /// Whether the error came from looking a name up.
    var isNameResolution: Bool {
        if case .dns = self {
            return true
        }
        return false
    }

    /// The error's number, for a report: no text.
    var number: Int32 {
        switch self {
        case let .posix(code): code.rawValue
        case let .dns(code): code
        case let .tls(code): code
        default: -1
        }
    }
}

/// Lets exactly one of several callers through: the first.
final class Once: Sendable {
    private let claimed = Mutex(false)

    func claim() -> Bool {
        claimed.withLock { claimed in
            defer { claimed = true }
            return !claimed
        }
    }
}
