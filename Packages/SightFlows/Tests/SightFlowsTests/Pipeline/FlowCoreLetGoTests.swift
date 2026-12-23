// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// Each way in which nothing might be known of a connection any longer while something of it still waits to be written:
/// want of room, want of time, an answer that seemed the last one, and a write that fails meanwhile. When its program
/// turns out a browser's, where it went is not stored all the same, or is cleared (store.md §15.9).
struct FlowCoreLetGoTests {
    /// What of the connections waits when their program's signature is read.
    enum Waiting: CaseIterable, CustomTestStringConvertible {
        case firstRecords, firstRecordsBeingWritten, ends

        var testDescription: String {
            switch self {
            case .firstRecords: "their first records wait"
            case .firstRecordsBeingWritten: "their first records are being written"
            case .ends: "only their ends wait"
            }
        }
    }

    /// Five connections of one renamed copy of a browser, all over, and the store at a stand: it fails each write where
    /// the first records are to wait, and answers none where something is to be under way.
    private static func over(
        _ waiting: Waiting,
        signedAt: Double,
        limits: FlowLimits = FlowLimits()
    ) -> (bench: CoreBench, flows: [MadeFlow]) {
        let one = MadeProcess.renamed(10, signedAt: signedAt)
        var (bench, flows) = CoreBench.handedOver(
            one, one, one, one, one, limits: limits, isStored: waiting == .ends
        )
        bench.storeAnswers = waiting == .firstRecords
        bench.sink.failures = Array(repeating: .writeFailed, count: waiting == .firstRecords ? 1000 : 0)
        if waiting == .firstRecordsBeingWritten {
            bench.commit()
        }
        for flow in flows {
            bench.end(flow)
        }
        return (bench, flows)
    }

    private static func expectTakenBack(
        _ flows: [MadeFlow],
        _ bench: inout CoreBench,
        _ waiting: Waiting,
        failure: FlowSinkError? = nil
    ) {
        #expect(flows.allSatisfy { !bench.wasFarEndStored($0) } || waiting == .ends)
        bench.sink.failures = [failure]
        bench.answerStore()
        bench.pass(40)
        bench.commit()
        #expect(flows.map { bench.isFarEndKept($0) } == flows.map { _ in false })
        #expect(flows.allSatisfy { bench.row($0)?.isOpen == false })
        let isStored = waiting == .ends || (waiting == .firstRecordsBeingWritten && failure == nil)
        #expect(flows.allSatisfy { bench.wasFarEndStored($0) == isStored })
        let number = flows.count
        #expect(bench.core.counts.farEndsTakenBack == (isStored ? .of(after: number) : .of(before: number)))
        #expect(bench.core.counts.farEndsUnsettled == FlowCounts.FarEndsUnsettled())
        #expect(bench.core.ended.isEmpty)
        #expect(bench.sink.refusals.isEmpty)
        #expect(bench.core.counts.changesRefused == 0)
    }

    // MARK: - Room and time

    /// More are over than are remembered once they are stored. A regular commit passes at 120, before the signature.
    @Test(arguments: Waiting.allCases, [nil, .writeFailed, .refused] as [FlowSinkError?])
    func `none is let go of for want of room while something of it waits`(waiting: Waiting, failure: FlowSinkError?) {
        var (bench, flows) = Self.over(waiting, signedAt: 122, limits: FlowLimits(ended: 2))
        bench.pass(121 - bench.now)
        #expect(bench.core.ended.count == 5)
        bench.pass(130 - bench.now)
        Self.expectTakenBack(flows, &bench, waiting, failure: failure)
    }

    /// The store takes nothing for longer than an answer is waited for.
    @Test(arguments: Waiting.allCases, [nil, .writeFailed, .refused] as [FlowSinkError?])
    func `none is let go of for want of time while something of it waits`(waiting: Waiting, failure: FlowSinkError?) {
        var (bench, flows) = Self.over(waiting, signedAt: 1000)
        bench.pass(1010 - bench.now)
        Self.expectTakenBack(flows, &bench, waiting, failure: failure)
    }

    /// Once all of it is written the bounds hold again, and what they let go of is counted.
    @Test func `what is written is let go of`() {
        var (bench, flows) = Self.over(.firstRecords, signedAt: 2000, limits: FlowLimits(ended: 2))
        #expect(bench.core.ended.count == 5)
        bench.sink.failures = []
        bench.commit()
        #expect(bench.core.ended.count == 2)
        #expect(bench.core.counts.farEndsUnsettled.roomLimit == 3)
        bench.pass(700)
        #expect(bench.core.ended.isEmpty)
        #expect(bench.core.counts.farEndsUnsettled.timeLimit == 2)
        #expect(flows.map { bench.isFarEndKept($0) } == flows.map { _ in true })
        #expect(bench.core.asks.isEmpty)
    }

    // MARK: - An answer that seemed the last

    /// A program that is no browser's, by its signature: no other answer is waited for. Then a browser's program runs
    /// under the same process identifier, and another connection has the process asked about.
    @Test(arguments: [false, true])
    func `a first record that waits is put right though its answer was final`(isOver: Bool) {
        var (bench, flows) = CoreBench.handedOver(MadeProcess(pid: 10))
        #expect(bench.core.counts.farEndsKept.bySignature == 1)
        bench.storeAnswers = false
        if isOver {
            bench.end(flows[0])
        }
        bench.add(.renamed(10))
        let next = MadeFlow(2, .renamed(10), at: 108)
        bench.look(.appeared(next.record()))
        bench.pass(1)
        if !isOver {
            bench.look(.updated(flows[0].record(lastSeen: bench.now)))
        }
        bench.answerStore()
        bench.commit()
        #expect((flows + [next]).map { bench.isFarEndKept($0) } == [false, false])
        #expect(!bench.wasFarEndStored(flows[0]))
        #expect(bench.row(flows[0])?.attribution.process?.signing.value == MadeProcess(pid: 10).signing, "it stays")
        #expect(bench.core.counts.farEndsTakenBack == .of(before: 1))
        if !isOver {
            bench.end(flows[0])
            bench.commit()
        }
        #expect(bench.row(flows[0])?.isOpen == false)
        #expect(bench.sink.refusals.isEmpty)
    }

    /// The same while it is being written. The store takes no revision of a final answer, so what it took stays
    /// (store.md §15.9); what it did not take waits again, and is put right.
    @Test(arguments: [nil, .writeFailed, .refused] as [FlowSinkError?], [false, true])
    func `a write that fails is put right though the answer was final`(failure: FlowSinkError?, isOver: Bool) {
        var (bench, flows) = CoreBench.handedOver(MadeProcess(pid: 10))
        bench.storeAnswers = false
        bench.commit()
        if isOver {
            bench.end(flows[0])
        }
        bench.add(.renamed(10))
        let next = MadeFlow(2, .renamed(10), at: 108)
        bench.look(.appeared(next.record()))
        bench.pass(1)
        bench.sink.failures = [failure]
        bench.answerStore()
        bench.pass(20)
        bench.commit()
        #expect((flows + [next]).map { bench.isFarEndKept($0) } == [failure == nil, false])
        #expect(bench.core.counts.farEndsTakenBack == .of(before: failure == nil ? 0 : 1))
        if !isOver {
            bench.end(flows[0])
            bench.commit()
        }
        #expect(bench.row(flows[0])?.isOpen == false)
        #expect(bench.sink.refusals.isEmpty)
        #expect(bench.core.counts.changesRefused == 0)
    }

    /// What an agent's session did is the agent's, whatever program made it (`BrowserRule`). The process going on
    /// outside the session, as a browser, says nothing of what it did inside.
    @Test(arguments: [false, true], [false, true])
    func `what a session did stays, though a browser's program runs there since`(isBeingWritten: Bool, isOver: Bool) {
        var (bench, flows) = CoreBench.handedOver(.tool(10))
        #expect(bench.core.counts.farEndsKept.inSession == 1)
        bench.storeAnswers = false
        if isBeingWritten {
            bench.commit()
        }
        if isOver {
            bench.end(flows[0])
        }
        bench.add(.renamed(10))
        let next = MadeFlow(2, .renamed(10), at: 108)
        bench.look(.appeared(next.record()))
        bench.pass(1)
        bench.sink.failures = isBeingWritten ? [.writeFailed] : []
        bench.answerStore()
        bench.pass(20)
        bench.commit()
        #expect((flows + [next]).map { bench.isFarEndKept($0) } == [true, false])
        #expect(bench.core.counts.farEndsTakenBack == .of())
        #expect(bench.sink.refusals.isEmpty)
    }

    /// The program is on no list yet when its signature is read, so the connection is settled. Its first record still
    /// waits, or its write fails, when the program joins the list.
    @Test(arguments: [Waiting.firstRecords, .firstRecordsBeingWritten], [false, true])
    func `a signature that was read counts when the list changes`(waiting: Waiting, isOver: Bool) {
        var (bench, flows) = CoreBench.handedOver(.renamed(10, signedAt: 110))
        bench.core.use(BrowserList(bundlePaths: [], signatures: []))
        bench.takeSteps()
        bench.storeAnswers = false
        if waiting == .firstRecordsBeingWritten {
            bench.commit()
        }
        if isOver {
            bench.end(flows[0])
        }
        bench.pass(CoreBench.settled - bench.now)
        bench.core.use(MadeProcess.browsers)
        bench.sink.failures = waiting == .firstRecordsBeingWritten ? [.writeFailed] : []
        bench.answerStore()
        bench.pass(20)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(!bench.wasFarEndStored(flows[0]))
        #expect(bench.row(flows[0])?.isOpen == !isOver)
        #expect(bench.sink.refusals.isEmpty)
        #expect(bench.core.counts.changesRefused == 0)
    }

    // MARK: - An end that no provider reported

    /// The provider's stream ends, and the next opening leaves the connection out: it ended inside the gap.
    @Test(arguments: [false, true])
    func `one that ended inside a gap is taken back too`(isStored: Bool) {
        var (bench, flows) = CoreBench.handedOver(.renamed(10, signedAt: 110), isStored: isStored)
        bench.core.streamEnded(.sampling)
        bench.pass(1)
        bench.subscribe()
        #expect(bench.core.open.flows.isEmpty)
        #expect(bench.core.ended.count == 1)
        bench.pass(CoreBench.settled - bench.now)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(bench.row(flows[0])?.isOpen == false)
        #expect(bench.wasFarEndStored(flows[0]) == isStored)
        #expect(bench.core.counts.farEndsTakenBack == (isStored ? .of(after: 1) : .of(before: 1)))
        #expect(bench.sink.refusals.isEmpty)
    }

    // MARK: - After the last write

    /// Nothing is written any more, so nothing is said to be taken back.
    @Test func `an answer that comes after a quit changes nothing`() {
        var (bench, flows) = CoreBench.handedOver(.renamed(10, signedAt: 110), .renamed(11, signedAt: 110))
        bench.end(flows[0])
        bench.quit()
        let counts = bench.core.counts
        #expect(counts.farEndsUnsettled.quitting == 2)
        bench.pass(10)
        for process in [MadeProcess.renamed(10), .renamed(11)] {
            bench.core.take(process.answer(at: 120), of: process.key, at: bench.moment)
        }
        #expect(bench.core.counts == counts)
        #expect(bench.core.queue.items.isEmpty)
    }
}

/// Many short connections of a few programs whose signatures come late, a store that is slow and fails, and room for
/// few: every order of these that a seed gives.
struct FlowCrowdTests {
    @Test(arguments: UInt64(0) ..< 300)
    func `whatever waits when its program is known goes out without its far end`(seed: UInt64) {
        var random = SeededGenerator(seed: seed)
        let limits = FlowLimits(
            held: 8,
            queue: Int.random(in: 24 ... 60, using: &random),
            batch: Int.random(in: 1 ... 9, using: &random),
            endedWait: .seconds(random.oneIn(2) ? 600 : 9),
            ended: Int.random(in: 0 ... 3, using: &random)
        )
        var bench = CoreBench(limits: limits)
        var processes = (0 ..< 4).map { MadeProcess.renamed(20 + $0, signedAt: random.seconds(5 ... 90)) }
        processes.append(MadeProcess(pid: 30))
        for process in processes {
            bench.add(process)
        }
        bench.tick()
        bench.subscribe()
        bench.subscribeToSessions()
        var open: [MadeFlow] = []
        var number = 0
        while bench.now < 100 {
            bench.pass(random.seconds(0.1 ... 2))
            switch Int.random(in: 0 ..< 12, using: &random) {
            case 0 ... 4 where bench.core.canRead(.sampling):
                number += 1
                open.append(MadeFlow(number, processes.randomElement(using: &random), at: bench.now))
                bench.look(.appeared(open[open.count - 1].record()))
            case 5 ... 7 where bench.core.canRead(.sampling) && !open.isEmpty:
                bench.end(open.remove(at: Int.random(in: 0 ..< open.count, using: &random)))
            case 8: bench.storeAnswers = false
            case 9: bench.answerStore()
            case 10: bench.sink.failures = [.writeFailed]
            case 11: bench.add(.renamed(30, signedAt: bench.now))
            default: break
            }
        }
        bench.sink.failures = []
        bench.answerStore()
        bench.pass(40)
        bench.commit()
        #expect(bench.core.queue.items.isEmpty)
        #expect(bench.sink.refusals.isEmpty, "seed \(seed)")
        #expect(bench.core.counts.changesRefused == 0, "seed \(seed)")
        bench.checkTakenBack(seed)
    }
}
