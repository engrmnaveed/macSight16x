// SPDX-License-Identifier: Apache-2.0

import Dispatch
import Foundation
import SightActorsCore
import SightCore
import SightSampling
import Synchronization
import Testing

/// A signing reader that holds each read until the test lets it go, and notes which processes it was asked about.
final class GatedSigningReader: SigningReader {
    let readings: [ProcessKey: Result<SignatureReading, ReadFailure>]
    private let gate = DispatchSemaphore(value: 0)
    private let asked = Mutex<[ProcessKey]>([])

    init(_ readings: [ProcessKey: Result<SignatureReading, ReadFailure>]) {
        self.readings = readings
    }

    var askedAbout: [ProcessKey] {
        asked.withLock { $0 }
    }

    func letGo(_ count: Int = 1) {
        for _ in 0 ..< count {
            gate.signal()
        }
    }

    func readSigning(of process: ProcessKey) -> Result<SignatureReading, ReadFailure> {
        asked.withLock { $0.append(process) }
        // A read the test never lets go ends after five seconds, so a broken rule fails a test instead of hanging it.
        _ = gate.wait(timeout: .now() + .seconds(5))
        return readings[process] ?? .failure(.gone)
    }

    /// Waits, up to two seconds, until the reader has been asked about `count` processes.
    func waitUntilAsked(_ count: Int) async {
        for _ in 0 ..< 200 where askedAbout.count < count {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}

/// The signing queue: off the caller, one check at a time, a look's plan in place of the one before.
struct SigningQueueTests {
    static let unlimited = SigningBudget(rest: .max, total: .max)

    static func request(_ pid: Int32, _ priority: SigningPriority = .rest) -> SigningRequest {
        SigningBookTests.request(pid, "p\(pid)", priority)
    }

    static func readings(_ pids: [Int32]) -> [ProcessKey: Result<SignatureReading, ReadFailure>] {
        Dictionary(uniqueKeysWithValues: pids.map { pid in
            let request = request(pid)
            return (request.key, .success(SigningBookTests.reading(request)))
        })
    }

    @Test func `a look's plan returns at once; the checks run on the queue, most urgent first`() async {
        let reader = GatedSigningReader(Self.readings([1, 2, 3]))
        let queue = SigningQueue(reader: reader, budget: Self.unlimited)
        let plan = queue.plan([Self.request(1), Self.request(2, .focus), Self.request(3, .holdsSocket)])
        // The plan came back while the first check is held: the caller never waits for a check.
        #expect(plan.checks.map(\.key.pid) == [2, 3, 1])
        #expect(queue.signatures().isEmpty)
        reader.letGo(3)
        await queue.idle()
        #expect(reader.askedAbout.map(\.pid) == [2, 3, 1])
        #expect(Set(queue.signatures().keys) == Set([1, 2, 3].map { Fixture.key($0) }))
        #expect(queue.counts.checked == 3)
        #expect(queue.counts.signed == 3)
        // A later look that wants the same programs plans nothing.
        #expect(queue.plan([Self.request(1), Self.request(2), Self.request(3)]).checks.isEmpty)
    }

    @Test func `a new plan replaces what was not begun, and the check under way is not planned again`() async {
        let reader = GatedSigningReader(Self.readings([1, 2, 3, 4]))
        let queue = SigningQueue(reader: reader, budget: Self.unlimited)
        queue.plan([Self.request(1), Self.request(2), Self.request(3)])
        await reader.waitUntilAsked(1)
        let next = queue.plan([Self.request(1), Self.request(4)])
        #expect(next.checks.map(\.key.pid) == [4])
        reader.letGo(2)
        await queue.idle()
        #expect(reader.askedAbout.map(\.pid) == [1, 4])
        #expect(Set(queue.signatures().keys) == Set([1, 4].map { Fixture.key($0) }))
    }

    @Test func `forgetting a process drops its signature, its planned check, and the result of one under way`() async {
        let reader = GatedSigningReader(Self.readings([1, 2, 3]))
        let queue = SigningQueue(reader: reader, budget: Self.unlimited)
        queue.plan([Self.request(1), Self.request(2), Self.request(3)])
        await reader.waitUntilAsked(1)
        queue.forget([Fixture.key(1), Fixture.key(2)])
        reader.letGo(2)
        await queue.idle()
        #expect(reader.askedAbout.map(\.pid) == [1, 3])
        #expect(Set(queue.signatures().keys) == [Fixture.key(3)])
        queue.forget([Fixture.key(3)])
        #expect(queue.signatures().isEmpty)
    }

    @Test func `failures are counted by kind, and what the budget left is counted`() async {
        let reader = GatedSigningReader([
            Fixture.key(1): .failure(.gone),
            Fixture.key(2): .failure(.refused),
        ])
        let queue = SigningQueue(reader: reader, budget: SigningBudget(rest: 2, total: 8))
        let plan = queue.plan([Self.request(1), Self.request(2), Self.request(3)])
        #expect(plan.deferred == 1)
        reader.letGo(2)
        await queue.idle()
        #expect(queue.counts.checked == 2)
        #expect(queue.counts.gone == 1)
        #expect(queue.counts.unreadable == 1)
        #expect(queue.counts.deferred == 1)
        #expect(queue.signatures().isEmpty)
    }
}
