// SPDX-License-Identifier: Apache-2.0

import Dispatch
import Foundation
import SightActorsCore
import SightCore
@testable import SightSampling
@testable import SightSamplingLive
import Synchronization
import Testing

/// The reader starts after the alarm is armed. A test can also hold the alarm past the deadline.
final class SigningTestClock: SigningClock {
    private struct State {
        var now = DispatchTime(uptimeNanoseconds: 1)
        var deadline: DispatchTime?
        var fire: (@Sendable () -> Void)?
    }

    private let state = Mutex(State())
    private let ringOnCancel: Bool

    init(ringOnCancel: Bool = false) {
        self.ringOnCancel = ringOnCancel
    }

    var now: DispatchTime {
        state.withLock { $0.now }
    }

    func alarm(at deadline: DispatchTime, fire: @escaping @Sendable () -> Void) -> @Sendable () -> Void {
        state.withLock {
            $0.deadline = deadline
            $0.fire = fire
        }
        return { [self] in
            if ringOnCancel {
                fire()
            }
            state.withLock {
                if $0.deadline == deadline {
                    $0.fire = nil
                }
            }
        }
    }

    func advance(_ step: DispatchTimeInterval, ringing: Bool = true) {
        let fire = state.withLock { state -> (@Sendable () -> Void)? in
            let advanced = state.now + step
            state.now = advanced
            guard ringing, let deadline = state.deadline, state.now >= deadline else { return nil }
            return state.fire
        }
        fire?()
    }
}

extension SigningQueueTests {
    /// Releases each call independently, so the second can return before the first.
    struct Script: SigningReader {
        let held: [ProcessKey: GatedSigningReader]
        let clock = SigningTestClock()
        let checks: SignatureChecks
        let replacement: SigningRequest?

        init(_ pids: [Int32], replacement: SigningRequest? = nil) {
            self.replacement = replacement
            checks = SignatureChecks(clock: clock)
            held = Dictionary(uniqueKeysWithValues: pids.map { pid in
                let request = SigningQueueTests.request(pid)
                var answers = SigningQueueTests.readings([pid])
                if pid == 2 {
                    answers[request.key] = .success(SignatureReading(identity: .ofNobody, path: request.path))
                }
                return (request.key, GatedSigningReader(answers))
            })
        }

        func readSigning(of process: ProcessKey) -> Result<SignatureReading, ReadFailure> {
            if let replacement, replacement.key == process, held[process]?.askedAbout.isEmpty != true {
                return .success(SignatureReading(identity: .ofNobody, path: replacement.path))
            }
            if let reader = held[process] {
                return reader.readSigning(of: process)
            }
            return .success(SignatureReading(identity: .ofNobody, path: SigningQueueTests.request(process.pid).path))
        }

        subscript(_ pid: Int32) -> GatedSigningReader {
            held[SigningQueueTests.key(pid)]!
        }

        func release() {
            for reader in held.values {
                reader.open()
            }
        }

        func queue() -> SigningQueue {
            SigningQueue(reader: self, checks: checks)
        }
    }

    static func waitForReturns(_ count: Int, _ queue: SigningQueue) async {
        while queue.counts.returnedLate < count, !Task.isCancelled {
            await Task.yield()
        }
        #expect(queue.counts.returnedLate == count)
    }

    @Test func `a team and nobody are both discarded after ten seconds without holding the next check`() async {
        let script = Script([1, 2])
        defer { script.release() }
        let queue = script.queue()
        queue.plan([Self.request(1), Self.request(2), Self.request(3)], budget: Self.unlimited)
        for pid: Int32 in [1, 2] {
            #expect(await script[pid].isAsked())
            script.clock.advance(.milliseconds(9999))
            #expect(queue.results().unreadable[Self.key(pid)] == nil)
            script.clock.advance(.milliseconds(1))
        }
        #expect(await Self.isIdle(queue))
        let results = queue.results()
        #expect(Set(results.signatures.keys) == [Self.key(3)])
        #expect(results.unreadable.mapValues(\.failure) == [Self.key(1): .timedOut, Self.key(2): .timedOut])
        #expect(!results.isPaused)
        #expect(queue.counts.checked == 3 && queue.counts.unreadable == 2 && queue.counts.timedOut == 2)
        #expect(queue.counts.gone == 0 && queue.counts.signed == 1)
        script[2].open()
        await Self.waitForReturns(1, queue)
        #expect(queue.results() == results)
        #expect(script.checks.leftBehind.count == 1)
        script[1].open()
        await Self.waitForReturns(2, queue)
        #expect(queue.results() == results)
        #expect(queue.counts.checked == 3 && queue.counts.signed == 1)
    }

    @Test func `a retry while still out costs no budget and starts the next wait`() async {
        let script = Script([1])
        defer { script.release() }
        let queue = script.queue()
        let first = Self.request(1, .focus)
        let budget = SigningBudget(rest: 1, holders: 0, total: 1)
        queue.plan([first], budget: budget)
        #expect(await script[1].isAsked())
        script.clock.advance(.seconds(10))
        for _ in 1 ..< SigningBook.retryAfter {
            #expect(queue.plan([first], budget: budget).checks.isEmpty)
        }
        let next = Self.request(2)
        #expect(queue.plan([first, next], budget: budget).checks == [next])
        #expect(await Self.isIdle(queue))
        #expect(script[1].askedAbout == [first.key])
        script[1].open()
        await Self.waitForReturns(1, queue)
        #expect(queue.results().unreadable[first.key]?.failures == 2)
        for _ in 1 ..< SigningBook.retryDelays[1] {
            #expect(queue.plan([first], budget: budget).checks.isEmpty)
        }
        #expect(queue.plan([first], budget: budget).checks == [first])
        #expect(await Self.isIdle(queue))
        #expect(script[1].askedAbout == [first.key, first.key])
        #expect(queue.results().signatures[first.key] != nil)
    }

    @Test func `a full queue reports the pause, keeps only the latest plan and resumes on one return`() async {
        let script = Script([1, 2, 3, 4])
        defer { script.release() }
        let queue = script.queue()
        let provider = Measure.provider(over: OwnTree(), signing: queue, clock: HandClock())
        queue.plan((1 ... 4).map { Self.request($0) }, budget: Self.unlimited)
        for pid: Int32 in 1 ... 3 {
            #expect(await script[pid].isAsked())
            script.clock.advance(.seconds(10))
        }
        #expect(await provider.status.signingPaused)
        #expect(queue.counts.checked == 3 && queue.counts.timedOut == 3)
        queue.plan([Self.request(5), Self.request(6)], budget: Self.unlimited)
        queue.forget([Self.key(5)])
        #expect(script[4].askedAbout.isEmpty)
        #expect(queue.results().signatures.isEmpty)
        script[2].open()
        await Self.waitForReturns(1, queue)
        #expect(await Self.isIdle(queue))
        #expect(script[4].askedAbout.isEmpty && queue.counts.checked == 4)
        #expect(await !provider.status.signingPaused)
        #expect(Set(queue.results().signatures.keys) == [Self.key(6)])
        script.release()
        await Self.waitForReturns(3, queue)
    }

    @Test(arguments: [true, false])
    func `forget before or after timeout keeps a late team off a reused process number`(before: Bool) async {
        let old = Self.request(1)
        var new = Self.request(9)
        new.key = ProcessKey(pid: old.key.pid, startMicroseconds: old.key.startMicroseconds + 1)
        let script = Script([1], replacement: new)
        defer { script.release() }
        let queue = script.queue()
        queue.plan([old], budget: Self.unlimited)
        #expect(await script[1].isAsked())
        if before {
            queue.forget([old.key])
        }
        script.clock.advance(.seconds(10))
        if !before {
            queue.forget([old.key])
        }
        #expect(queue.plan([new], budget: Self.unlimited).checks == [new])
        #expect(await Self.isIdle(queue))
        script[1].open()
        await Self.waitForReturns(1, queue)
        #expect(queue.results().unreadable.isEmpty)
        #expect(queue.results().signatures == [new.key: SignatureReading(identity: .ofNobody, path: new.path)])
        #expect(queue.counts.timedOut == 1 && queue.counts.signed == 1)
    }

    @Test func `a changed path is checked while the old path of that very process is still out`() async {
        let old = Self.request(1)
        var new = old
        new.path = Self.request(9).path
        let script = Script([1], replacement: new)
        defer { script.release() }
        let queue = script.queue()
        queue.plan([old], budget: Self.unlimited)
        #expect(await script[1].isAsked())
        script.clock.advance(.seconds(10))
        #expect(queue.plan([new], budget: Self.unlimited).checks == [new])
        #expect(await Self.isIdle(queue))
        let found = queue.results()
        #expect(found.signatures[new.key] == SignatureReading(identity: .ofNobody, path: new.path))
        #expect(found.unreadable.isEmpty && script.checks.leftBehind.count == 1)
        script.release()
        await Self.waitForReturns(1, queue)
        #expect(queue.results() == found)
    }

    @Test func `three processes at one hanging path leave room for a healthy program and end the first pass`() async {
        let script = Script([1])
        defer { script.release() }
        let queue = script.queue()
        let path = Self.request(1).path
        let copies = (1 ... 3).map { SigningRequest(key: Self.key($0), path: path, priority: .rest) }
        let healthy = Self.request(4)
        let requests = copies + [healthy]
        let readings = requests.map { request in
            ProcessReading(pid: request.key.pid, facts: .success(ProcessFacts(
                key: request.key, parent: .unknown(.notReported), ownerUserID: .known(501),
                executablePath: .known(request.path), name: .unknown(.notReported),
                workingDirectory: .unknown(.notReported)
            )))
        }
        var state = SamplingState(configuration: SamplingConfiguration(personUserID: 501, connectionIDBase: UUID()))
        var pass = FirstPass()
        func ended(at second: TimeInterval) -> Bool {
            let results = queue.results()
            let found = LookFindings(
                processes: .success(ProcessList(processes: readings, isComplete: true)),
                signing: results.signatures, sockets: [:]
            )
            _ = state.look(at: Date(timeIntervalSince1970: second), causes: [], found: found)
            return pass.endsWithLook(state, unreadable: results.unreadable)
        }
        #expect(!ended(at: 1))
        queue.plan(requests, budget: Self.unlimited)
        #expect(await script[1].isAsked())
        script.clock.advance(.seconds(10))
        #expect(await Self.isIdle(queue))
        #expect(script.checks.leftBehind.count == 1 && !queue.results().isPaused)
        #expect(queue.counts.timedOut == 3 && queue.counts.checked == 4)
        #expect(queue.results().signatures[healthy.key]?.path == healthy.path)
        #expect(copies.allSatisfy { queue.results().unreadable[$0.key]?.failure == .timedOut })
        #expect(ended(at: 2))
        // Another process first seen after the timeout gets its own answer immediately, even with no budget.
        let later = SigningRequest(key: Self.key(5), path: path, priority: .rest)
        #expect(queue.plan([later], budget: SigningBudget(rest: 0, holders: 0, total: 0)).deferred == 0)
        #expect(queue.results().unreadable[later.key]?.failure == .timedOut)
        script.release()
        await Self.waitForReturns(1, queue)
        #expect(queue.counts.timedOut == 4 && queue.counts.signed == 1)
    }

    @Test(arguments: [9999, 10000])
    func `the returning worker checks the deadline even before the timer runs`(milliseconds: Int) async {
        let script = Script([1])
        defer { script.release() }
        let queue = script.queue()
        queue.plan([Self.request(1)], budget: Self.unlimited)
        #expect(await script[1].isAsked())
        script.clock.advance(.milliseconds(milliseconds), ringing: false)
        script[1].open()
        #expect(await Self.isIdle(queue))
        #expect(queue.counts.signed == (milliseconds < 10000 ? 1 : 0))
        #expect(queue.counts.timedOut == (milliseconds < 10000 ? 0 : 1))
        #expect(queue.counts.returnedLate == queue.counts.timedOut)
        #expect(script.checks.leftBehind.isEmpty)
    }
}
