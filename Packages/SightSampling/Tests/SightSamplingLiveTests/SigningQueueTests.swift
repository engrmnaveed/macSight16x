// SPDX-License-Identifier: Apache-2.0

import Dispatch
import Foundation
import SightActorsCore
import SightCore
import SightSampling
import SightSamplingLive
import Synchronization
import Testing

/// A signing reader that holds its reads until the test opens it, and notes which processes it was asked about.
final class GatedSigningReader: SigningReader {
    let readings: [ProcessKey: Result<SignatureReading, ReadFailure>]
    private let gate = DispatchSemaphore(value: 0)
    private let asked = Mutex<[ProcessKey]>([])
    /// Says so each time the reader is asked about a process.
    private let (questions, question) = AsyncStream<Void>.makeStream()

    init(_ readings: [ProcessKey: Result<SignatureReading, ReadFailure>]) {
        self.readings = readings
    }

    var askedAbout: [ProcessKey] {
        asked.withLock { $0 }
    }

    /// Lets go the read it holds, and every one after it.
    func open() {
        gate.signal()
    }

    func readSigning(of process: ProcessKey) -> Result<SignatureReading, ReadFailure> {
        asked.withLock { $0.append(process) }
        question.yield()
        gate.wait()
        // Once open, it stays so: each read lets the next one through.
        gate.signal()
        return readings[process] ?? .failure(.gone)
    }

    /// Waits until the reader is asked about a process, and gives whether it was: not once the test is cancelled.
    func isAsked() async -> Bool {
        await questions.contains { true }
    }
}

/// The signing queue: off the caller, one check at a time, a look's plan in place of the one before.
@Suite(.timeLimit(.minutes(10)))
struct SigningQueueTests {
    static let unlimited = SigningBudget(rest: .max, holders: 0, total: .max)

    /// Runs a test on a queue whose reader holds its reads until the test opens it. The test's time limit opens it too,
    /// wherever the test then is: a queue that makes its caller wait for a held read fails, and does not hang the run.
    static func holdingReads(
        _ readings: [ProcessKey: Result<SignatureReading, ReadFailure>],
        _ test: (GatedSigningReader, SigningQueue) async -> Void
    ) async {
        let reader = GatedSigningReader(readings)
        await withTaskCancellationHandler {
            await test(reader, SigningQueue(reader: reader))
        } onCancel: {
            reader.open()
        }
    }

    /// Waits until every check planned so far has run, and gives whether it has: not once the test is cancelled.
    static func isIdle(_ queue: SigningQueue) async -> Bool {
        let (idles, idle) = AsyncStream<Void>.makeStream()
        Task {
            await queue.idle()
            idle.yield()
        }
        return await idles.contains { true }
    }

    /// A made-up process on `pid`, started at a made-up time.
    static func key(_ pid: Int32) -> ProcessKey {
        ProcessKey(pid: pid, startMicroseconds: 1_795_000_001_000_000)
    }

    /// A made-up program for each pid, under `/opt/example`.
    static func request(_ pid: Int32, _ priority: SigningPriority = .rest) -> SigningRequest {
        SigningRequest(key: key(pid), path: ObservedString("/opt/example/bin/p\(pid)"), priority: priority)
    }

    static func readings(_ pids: [Int32]) -> [ProcessKey: Result<SignatureReading, ReadFailure>] {
        Dictionary(uniqueKeysWithValues: pids.map { pid in
            let request = request(pid)
            let identity = SigningIdentity(
                signingIdentifier: ObservedString("com.example.p\(pid)"),
                teamIdentifier: ObservedString("EXAMPLETM1"),
                isPlatformBinary: false,
                isAdHoc: false,
                validity: .anchoredToApple
            )
            return (request.key, .success(SignatureReading(identity: identity, path: request.path)))
        })
    }

    @Test func `a look's plan returns at once; the checks run on the queue, most urgent first`() async {
        await Self.holdingReads(Self.readings([1, 2, 3])) { reader, queue in
            let requests = [Self.request(1), Self.request(2, .focus), Self.request(3, .holdsSocket)]
            let plan = queue.plan(requests, budget: Self.unlimited)
            // The plan came back while the first check is held: the caller never waits for a check.
            #expect(plan.checks.map(\.key.pid) == [2, 3, 1])
            #expect(queue.signatures().isEmpty)
            reader.open()
            #expect(await Self.isIdle(queue))
            #expect(reader.askedAbout.map(\.pid) == [2, 3, 1])
            #expect(Set(queue.signatures().keys) == Set([1, 2, 3].map { Self.key($0) }))
            #expect(queue.counts.checked == 3)
            #expect(queue.counts.signed == 3)
            // A later look that wants the same programs plans nothing.
            let again = [Self.request(1), Self.request(2), Self.request(3)]
            #expect(queue.plan(again, budget: Self.unlimited).checks.isEmpty)
        }
    }

    @Test func `a new plan replaces what was not begun, and the check under way is not planned again`() async {
        await Self.holdingReads(Self.readings([1, 2, 3, 4])) { reader, queue in
            queue.plan([Self.request(1), Self.request(2), Self.request(3)], budget: Self.unlimited)
            #expect(await reader.isAsked())
            let next = queue.plan([Self.request(1), Self.request(4)], budget: Self.unlimited)
            #expect(next.checks.map(\.key.pid) == [4])
            reader.open()
            #expect(await Self.isIdle(queue))
            #expect(reader.askedAbout.map(\.pid) == [1, 4])
            #expect(Set(queue.signatures().keys) == Set([1, 4].map { Self.key($0) }))
        }
    }

    @Test func `forgetting a process drops its signature, its planned check, and the result of one under way`() async {
        await Self.holdingReads(Self.readings([1, 2, 3])) { reader, queue in
            queue.plan([Self.request(1), Self.request(2), Self.request(3)], budget: Self.unlimited)
            #expect(await reader.isAsked())
            queue.forget([Self.key(1), Self.key(2)])
            reader.open()
            #expect(await Self.isIdle(queue))
            #expect(reader.askedAbout.map(\.pid) == [1, 3])
            #expect(Set(queue.signatures().keys) == [Self.key(3)])
            queue.forget([Self.key(3)])
            #expect(queue.signatures().isEmpty)
        }
    }

    @Test func `failures are counted by kind, and what the budget left is counted`() async {
        await Self.holdingReads([
            Self.key(1): .failure(.gone),
            Self.key(2): .failure(.refused),
        ]) { reader, queue in
            let budget = SigningBudget(rest: 2, holders: 0, total: 8)
            let plan = queue.plan([Self.request(1), Self.request(2), Self.request(3)], budget: budget)
            #expect(plan.deferred == 1)
            reader.open()
            #expect(await Self.isIdle(queue))
            #expect(queue.counts.checked == 2)
            #expect(queue.counts.gone == 1)
            #expect(queue.counts.unreadable == 1)
            #expect(queue.counts.deferred == 1)
            #expect(queue.signatures().isEmpty)
        }
    }
}
