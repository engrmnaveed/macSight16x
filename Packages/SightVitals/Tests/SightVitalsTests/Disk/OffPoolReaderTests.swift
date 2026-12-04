// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore
@testable import SightVitals
import Synchronization
import Testing

/// A read that blocks its thread until the test lets it go. Nothing here waits on a clock: a cancel that did not work
/// would hang, and the time limit turns that into a failure.
final class StuckRead: Sendable {
    private let started = DispatchSemaphore(value: 0)
    private let gate = DispatchSemaphore(value: 0)
    private let runs = Mutex(0)

    /// How many times the read has begun.
    var begun: Int {
        runs.withLock { $0 }
    }

    /// The read: says it began, then waits to be let go.
    func block() {
        runs.withLock { $0 += 1 }
        started.signal()
        gate.wait()
    }

    /// Returns once the read has begun, without holding a thread of the cooperative pool.
    func untilStarted() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                self.started.wait()
                continuation.resume()
            }
        }
    }

    /// Lets the read finish.
    func release() {
        gate.signal()
    }
}

@Suite(.timeLimit(.minutes(1)))
struct OffPoolReaderTests {
    @Test func `a read returns what the work returned, or its failure`() async throws {
        let reader = OffPoolReader(label: "test")
        #expect(try await reader.run { () throws(SampleFailure) in 42 } == 42)
        await #expect(throws: SampleFailure.unavailable(.interfaceMissing)) {
            try await reader.run { () throws(SampleFailure) -> Int in throw .unavailable(.interfaceMissing) }
        }
    }

    @Test func `a cancelled caller returns at once, and other reads fail fast meanwhile`() async throws {
        let reader = OffPoolReader(label: "test")
        let stuck = StuckRead()
        let caller = Task { try await reader.run { () throws(SampleFailure) in stuck.block() } }
        await stuck.untilStarted()

        caller.cancel()
        await #expect(throws: SampleFailure.readFailed) { try await caller.value }
        await #expect(throws: SampleFailure.readFailed) {
            try await reader.run { () throws(SampleFailure) in 1 }
        }

        stuck.release()
        await reader.drained()
        #expect(try await reader.run { () throws(SampleFailure) in 2 } == 2)
        #expect(stuck.begun == 1)
    }

    @Test func `a caller cancelled before its read begins never runs it`() async throws {
        let reader = OffPoolReader(label: "test")
        let runs = Mutex(0)
        let caller = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await reader.run { () throws(SampleFailure) in runs.withLock { $0 += 1 } }
        }
        await #expect(throws: SampleFailure.readFailed) { try await caller.value }
        await reader.drained()
        #expect(runs.withLock { $0 } == 0)
        #expect(try await reader.run { () throws(SampleFailure) in 3 } == 3)
    }
}
