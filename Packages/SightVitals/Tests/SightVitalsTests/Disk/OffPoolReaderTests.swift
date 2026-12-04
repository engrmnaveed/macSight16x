// SPDX-License-Identifier: Apache-2.0

import Darwin
import Dispatch
import Foundation
import SightCore
@testable import SightVitals
import Synchronization
import Testing

/// A read that blocks its thread until the test lets it go. Nothing here waits on a clock: a caller that did not
/// return when it should would hang, and the time limit turns that into a failure.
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

/// Counts how often a read ran.
final class RunCount: Sendable {
    private let runs = Mutex(0)

    var value: Int {
        runs.withLock { $0 }
    }

    func add() {
        runs.withLock { $0 += 1 }
    }
}

@Suite(.timeLimit(.minutes(1)))
struct OffPoolReaderTests {
    static let patient = Duration.seconds(3600)

    /// Starts a read that blocks until `stuck` is released, and returns once it is running.
    static func startStuck(_ reader: OffPoolReader, _ stuck: StuckRead) async -> Task<Int, any Error> {
        let task = Task { try await reader.run { () throws(SampleFailure) in
            stuck.block()
            return 1
        } }
        await stuck.untilStarted()
        return task
    }

    /// Starts a read that returns `value`, and returns once its caller is waiting in line.
    static func startWaiting(_ reader: OffPoolReader, value: Int, runs: RunCount? = nil) async -> Task<Int, any Error> {
        let before = reader.waitingCallers
        let task = Task { try await reader.run { () throws(SampleFailure) in
            runs?.add()
            return value
        } }
        while reader.waitingCallers == before {
            await Task.yield()
        }
        return task
    }

    @Test func `a read returns what the work returned, or its failure`() async throws {
        let reader = OffPoolReader(label: "test")
        #expect(try await reader.run { () throws(SampleFailure) in 42 } == 42)
        await #expect(throws: SampleFailure.unavailable(.interfaceMissing)) {
            try await reader.run { () throws(SampleFailure) -> Int in throw .unavailable(.interfaceMissing) }
        }
    }

    @Test func `a caller that overlaps a read in flight waits its turn and gets its own result`() async throws {
        let reader = OffPoolReader(label: "test", patience: Self.patient)
        let stuck = StuckRead()
        let first = await Self.startStuck(reader, stuck)
        let second = await Self.startWaiting(reader, value: 2)

        stuck.release()
        #expect(try await first.value == 1)
        #expect(try await second.value == 2)
    }

    @Test func `a cancelled waiter returns at once, and its read never runs`() async throws {
        let reader = OffPoolReader(label: "test", patience: Self.patient)
        let stuck = StuckRead()
        let runs = RunCount()
        let first = await Self.startStuck(reader, stuck)
        let waiter = await Self.startWaiting(reader, value: 2, runs: runs)

        waiter.cancel()
        await #expect(throws: SampleFailure.readFailed) { try await waiter.value }
        stuck.release()
        #expect(try await first.value == 1)
        await reader.drained()
        #expect(runs.value == 0)
        #expect(reader.waitingCallers == 0)
    }

    @Test func `a cancelled caller whose read runs returns at once, and the line moves on`() async throws {
        let reader = OffPoolReader(label: "test", patience: Self.patient)
        let stuck = StuckRead()
        let first = await Self.startStuck(reader, stuck)

        first.cancel()
        await #expect(throws: SampleFailure.readFailed) { try await first.value }
        let next = await Self.startWaiting(reader, value: 3)
        stuck.release()
        #expect(try await next.value == 3)
        #expect(stuck.begun == 1)
    }

    @Test func `an overdue read lets go of the callers behind it, and new ones fail at once`() async throws {
        let reader = OffPoolReader(label: "test", patience: Self.patient)
        let stuck = StuckRead()
        let runs = RunCount()
        let first = await Self.startStuck(reader, stuck)
        let waiter = await Self.startWaiting(reader, value: 2, runs: runs)

        reader.expireCurrentRead()
        await #expect(throws: SampleFailure.readFailed) { try await waiter.value }
        await #expect(throws: SampleFailure.readFailed) {
            try await reader.run { () throws(SampleFailure) in runs.add() }
        }

        stuck.release()
        #expect(try await first.value == 1)
        await reader.drained()
        #expect(runs.value == 0)
        #expect(try await reader.run { () throws(SampleFailure) in 4 } == 4)
    }

    @Test func `a read becomes overdue once it has run longer than the reader's patience`() async throws {
        let reader = OffPoolReader(label: "test", patience: .milliseconds(10))
        let stuck = StuckRead()
        let first = await Self.startStuck(reader, stuck)

        // Whether a caller joins the line before the read is overdue (and is let go when it becomes so) or after
        // (and fails at once), it fails, and its read never runs.
        let runs = RunCount()
        await #expect(throws: SampleFailure.readFailed) {
            try await reader.run { () throws(SampleFailure) in runs.add() }
        }
        await #expect(throws: SampleFailure.readFailed) {
            try await reader.run { () throws(SampleFailure) in runs.add() }
        }

        stuck.release()
        #expect(try await first.value == 1)
        await reader.drained()
        #expect(runs.value == 0)
        #expect(try await reader.run { () throws(SampleFailure) in 5 } == 5)
    }

    @Test func `a timer is set only while someone waits behind a read`() async throws {
        let reader = OffPoolReader(label: "test", patience: Self.patient)
        let stuck = StuckRead()
        let first = await Self.startStuck(reader, stuck)
        #expect(!reader.isTimerSet)

        let waiter = await Self.startWaiting(reader, value: 2)
        #expect(reader.isTimerSet)
        waiter.cancel()
        await #expect(throws: SampleFailure.readFailed) { try await waiter.value }
        #expect(!reader.isTimerSet)

        let next = await Self.startWaiting(reader, value: 3)
        #expect(reader.isTimerSet)
        stuck.release()
        #expect(try await first.value == 1)
        #expect(try await next.value == 3)
        await reader.drained()
        #expect(!reader.isTimerSet)
    }

    @Test func `a caller that joins behind a read older than the patience is refused at once, with no timer`(
    ) async throws {
        let reader = OffPoolReader(label: "test", patience: .zero)
        let stuck = StuckRead()
        let runs = RunCount()
        let first = await Self.startStuck(reader, stuck)

        await #expect(throws: SampleFailure.readFailed) {
            try await reader.run { () throws(SampleFailure) in runs.add() }
        }
        #expect(!reader.isTimerSet)
        #expect(reader.waitingCallers == 0)

        stuck.release()
        #expect(try await first.value == 1)
        await reader.drained()
        #expect(runs.value == 0)
    }

    @Test func `a caller cancelled before its read begins never runs it`() async throws {
        let reader = OffPoolReader(label: "test")
        let runs = RunCount()
        let caller = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await reader.run { () throws(SampleFailure) in runs.add() }
        }
        await #expect(throws: SampleFailure.readFailed) { try await caller.value }
        await reader.drained()
        #expect(runs.value == 0)
        #expect(try await reader.run { () throws(SampleFailure) in 3 } == 3)
    }
}

/// Calls the reader 200,000 times from many tasks at once, with random cancels, failing reads and reads slower than
/// its patience, and checks that reads never overlap, every caller returns exactly once with its own result, and no
/// caller is left in line. `SIGHT_STRESS_PATIENCE_MS` sets the patience (2 ms by default, so slow reads become
/// overdue; at 1,000 none does). Run it on its own, and again under the thread sanitizer:
///
///     SIGHT_STRESS=offpool swift test --package-path Packages/SightVitals --filter OffPoolReaderStressTests
///     SIGHT_STRESS=offpool swift test --sanitize=thread --package-path Packages/SightVitals \
///         --filter OffPoolReaderStressTests
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIGHT_STRESS"] == "offpool"), .timeLimit(.minutes(30)))
struct OffPoolReaderStressTests {
    /// What the calls did, shared by every task.
    final class Tallies: Sendable {
        let state = Mutex(Tally())
    }

    struct Tally {
        var succeeded = 0
        var failed = 0
        var cancelled = 0
        var wrongValue = 0
        var running = 0
        var mostRunning = 0
    }

    @Test func `many overlapping, cancelled and slow calls`() async {
        let calls = ProcessInfo.processInfo.environment["SIGHT_STRESS_CALLS"].flatMap(Int.init) ?? 200_000
        let batch = 1000
        let patience = ProcessInfo.processInfo.environment["SIGHT_STRESS_PATIENCE_MS"].flatMap(Int.init) ?? 2
        let reader = OffPoolReader(label: "stress", patience: .milliseconds(patience))
        let tally = Tallies()

        for round in 0 ..< calls / batch {
            await withTaskGroup(of: Void.self) { group in
                for index in 0 ..< batch {
                    group.addTask { await Self.call(reader, value: round * batch + index, tally: tally) }
                }
            }
        }
        await reader.drained()

        let result = tally.state.withLock { $0 }
        print("OffPoolReader stress, patience \(patience) ms: \(calls) calls, \(result.succeeded) succeeded, "
            + "\(result.failed) failed "
            + "(\(result.cancelled) of all calls cancelled), at most \(result.mostRunning) read running at once")
        #expect(result.succeeded + result.failed == calls - calls % batch)
        #expect(result.wrongValue == 0)
        #expect(result.mostRunning == 1)
        #expect(result.succeeded > 0)
        #expect(reader.waitingCallers == 0)
        #expect(!reader.isTimerSet)
    }

    /// One call: a read that now and then is slower than the patience or fails, sometimes cancelled, with its outcome
    /// counted.
    static func call(_ reader: OffPoolReader, value: Int, tally: Tallies) async {
        let caller = Task { try await reader.run { () throws(SampleFailure) -> Int in
            try read(value, tally: tally)
        } }
        if Int.random(in: 0 ..< 8) == 0 {
            if Bool.random() {
                await Task.yield()
            }
            caller.cancel()
        }
        let result = await caller.result
        tally.state.withLock { tally in
            switch result {
            case let .success(returned) where returned == value: tally.succeeded += 1
            case .success: tally.wrongValue += 1
            case .failure: tally.failed += 1
            }
            if caller.isCancelled {
                tally.cancelled += 1
            }
        }
    }

    /// The read itself: counts how many run at once, and is now and then slow or failing.
    static func read(_ value: Int, tally: Tallies) throws(SampleFailure) -> Int {
        tally.state.withLock {
            $0.running += 1
            $0.mostRunning = max($0.mostRunning, $0.running)
        }
        defer { tally.state.withLock { $0.running -= 1 } }
        switch Int.random(in: 0 ..< 200) {
        case 0: usleep(3000) // slower than the patience: the read becomes overdue
        case 1: throw .readFailed
        default: break
        }
        return value
    }
}
