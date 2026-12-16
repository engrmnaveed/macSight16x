// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Shared

/// `spawn --count N` (finding F1): starts N copies of the lab, one after the other, each of which makes one connection
/// to the lab's server on 127.0.0.1 and ends: short-lived processes, as curl's are, whose flows the filter must
/// identify before they are gone. It starts only copies of itself, and waits for exactly those.
enum Spawn {
    static let maximumCount = 500
    static let defaultCount = 50
    /// The most one child may take before it is ended.
    static let childTimeoutNs: UInt64 = 10 * Nanoseconds.second
    /// How long a child waits for its connection.
    static let connectTimeoutNs: UInt64 = 2 * Nanoseconds.second

    /// Starts one child and gives how it ended and how long it ran.
    protocol ChildRunner: Sendable {
        func runChild(timeoutNs: UInt64) -> (ChildOutcome, UInt64)
    }

    static func run(count: Int, port: UInt16, runner: some ChildRunner) async -> SpawnRecord? {
        guard let server = AcceptingServer(port: port) else {
            return nil
        }
        let planned = min(max(1, count), maximumCount)
        let deadline = uptimeNanoseconds() + UInt64(planned) * (childTimeoutNs + Nanoseconds.second)
        async let accepted = onThread { server.serve(untilNs: deadline) }
        var record = await onThread { children(planned, runner: runner) }
        // The last child's connection may still be in the server's queue: a moment to take it, then stop.
        try? await Task.sleep(for: .milliseconds(300))
        server.stop()
        record.accepted = await accepted
        return record
    }

    /// Runs `planned` children one after the other, and counts how each ended.
    static func children(_ planned: Int, runner: some ChildRunner) -> SpawnRecord {
        var record = SpawnRecord(planned: planned)
        var histogram = Log2Histogram()
        for _ in 0 ..< planned {
            let (outcome, elapsedNs) = runner.runChild(timeoutNs: childTimeoutNs)
            switch outcome {
            case .exitedCleanly: record.exitedCleanly += 1
            case .exitedWithFailure: record.exitedWithFailure += 1
            case .timedOut: record.timedOut += 1
            case .notStarted: record.notStarted += 1
            }
            if outcome != .notStarted {
                histogram.record(elapsedNs)
            }
        }
        record.childNs = histogram.record
        return record
    }

    /// The child's whole work: one connection to the lab's port on 127.0.0.1, one byte, and the end. True when the byte
    /// was sent.
    static func child(port: UInt16) -> Bool {
        let connection = LoopbackSocket.connect(
            .ipv4,
            .tcp,
            port: port,
            untilNs: uptimeNanoseconds() + connectTimeoutNs
        )
        guard connection >= 0 else {
            return false
        }
        defer { close(connection) }
        return LoopbackSocket.send(connection, count: 1, untilNs: uptimeNanoseconds() + connectTimeoutNs) == 1
    }
}

/// Children that are copies of this program, started with the fixed arguments `spawn-child`, no environment, and no
/// input or output.
struct SelfRunner: Spawn.ChildRunner {
    /// This program's own file, as the system gives it.
    let executable: URL

    static func current() -> SelfRunner? {
        Bundle.main.executableURL.map { SelfRunner(executable: $0) }
    }

    func runChild(timeoutNs: UInt64) -> (ChildOutcome, UInt64) {
        let began = uptimeNanoseconds()
        let result = BoundedProcess.run(
            executable: executable, arguments: [Arguments.spawnChild], environment: [:], outputLimit: 0,
            timeoutNs: timeoutNs
        )
        let elapsed = uptimeNanoseconds() - began
        switch result.ending {
        case .notStarted: return (.notStarted, elapsed)
        case .timedOut, .outputTooLarge: return (.timedOut, elapsed)
        case let .exited(status): return (status == 0 ? .exitedCleanly : .exitedWithFailure, elapsed)
        case .signalled: return (.exitedWithFailure, elapsed)
        }
    }
}
