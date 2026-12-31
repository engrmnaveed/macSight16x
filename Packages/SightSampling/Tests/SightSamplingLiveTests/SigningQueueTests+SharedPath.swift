// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightActorsCore
import SightCore
import SightSampling
@testable import SightSamplingLive
import Testing

extension SigningQueueTests {
    /// Three processes running the same program, in the order in which the queue will ask about them.
    private static func sharingPath(from pid: Int32) -> [SigningRequest] {
        let path = request(pid).path
        return (pid ... pid + 2).map { SigningRequest(key: key($0), path: path, priority: .rest) }
    }

    @Test func `the alarm that pauses checks also answers every pending request for its path`() async {
        let script = Script([1, 2, 3])
        defer { script.release() }
        let queue = script.queue()
        let shared = Self.sharingPath(from: 3)
        let next = Self.request(6)
        queue.plan([Self.request(1), Self.request(2)] + shared + [next], budget: Self.unlimited)
        for pid: Int32 in 1 ... 3 {
            #expect(await script[pid].isAsked())
            script.clock.advance(.seconds(10))
        }

        // No worker is free to drain the rest of the plan. The alarm itself must have answered all three.
        let paused = queue.results()
        #expect(paused.isPaused && paused.signatures.isEmpty)
        #expect(shared.allSatisfy { paused.unreadable[$0.key]?.failure == .timedOut })
        #expect(queue.counts.checked == 5 && queue.counts.timedOut == 5)
        script[1].open()
        #expect(await Self.isIdle(queue))
        #expect(queue.results().signatures[next.key]?.path == next.path)
        #expect(queue.counts.checked == 6 && queue.counts.signed == 1)
        script.release()
        await Self.waitForReturns(3, queue)
    }

    @Test func `a worker back at the deadline before its alarm leaves the path free for the next process`() async {
        let shared = Self.sharingPath(from: 1)
        let reader = GatedSigningReader(Dictionary(uniqueKeysWithValues: shared.map { request in
            (request.key, .success(SignatureReading(identity: .ofNobody, path: request.path)))
        }))
        defer { reader.open() }
        let clock = SigningTestClock()
        let queue = SigningQueue(reader: reader, checks: SignatureChecks(clock: clock))
        queue.plan(shared, budget: Self.unlimited)
        #expect(await reader.isAsked())
        clock.advance(.seconds(10), ringing: false)
        reader.open()
        #expect(await Self.isIdle(queue))
        #expect(reader.askedAbout == shared.map(\.key))
        #expect(queue.counts.timedOut == 1 && queue.counts.returnedLate == 1)
        #expect(queue.counts.signed == 2)
        #expect(shared.dropFirst().allSatisfy { queue.results().signatures[$0.key]?.path == $0.path })
    }

    @Test func `a plan made as the alarm rings cannot count the running process twice`() async throws {
        let shared = Self.sharingPath(from: 1)
        let requests = shared + [Self.request(4)]
        for round in 0 ..< 256 {
            let script = Script([1])
            defer { script.release() }
            let queue = script.queue()
            queue.plan(requests, budget: Self.unlimited)
            try #require(await script[1].isAsked())
            // Exercise both orders and overlap. Fewer plans than the first retry wait, so in every order
            // each process gets exactly one answer. All plans ask for the check already in progress too.
            DispatchQueue.concurrentPerform(iterations: 8) { step in
                if step == round % 8 {
                    script.clock.advance(.seconds(10))
                } else {
                    queue.plan(requests, budget: Self.unlimited)
                }
            }
            try #require(await Self.isIdle(queue))
            let found = queue.results()
            script.release()
            await Self.waitForReturns(1, queue)
            try #require(queue.counts.timedOut == 3 && queue.counts.checked == 4)
            try #require(shared.allSatisfy { found.unreadable[$0.key]?.failures == 1 })
            try #require(found.signatures[Self.key(4)] != nil)
        }
    }
}
