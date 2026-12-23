// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// The connections that are over and still wait for their program's signature: how long, how many, what lets go of
/// them, and what is counted when none came (store.md §15.9).
struct FlowEndedListTests {
    // MARK: - What can remain

    /// Ten minutes after its end, to the moment.
    @Test func `a signature is waited for ten minutes after the end`() {
        for (signedAt, isKept) in [(700.0, false), (720.0, true)] {
            var (bench, flows) = CoreBench.handedOver(.renamed(10, signedAt: signedAt), isStored: true)
            bench.end(flows[0])
            #expect(bench.now == 107)
            bench.pass(599.999)
            #expect(bench.core.ended.isEmpty == !isKept)
            bench.pass(0.001)
            #expect(bench.core.ended.isEmpty)
            #expect(bench.core.counts.farEndsUnsettled.timeLimit == (isKept ? 1 : 0))
            bench.pass(60)
            #expect(bench.isFarEndKept(flows[0]) == isKept)
            #expect(bench.core.asks.isEmpty)
        }
    }

    @Test func `over the most that are remembered, the one that ended first is given up`() {
        var (bench, flows) = CoreBench.handedOver(
            .renamed(10, signedAt: 110), .renamed(11, signedAt: 110), .renamed(12, signedAt: 110),
            limits: FlowLimits(ended: 2),
            isStored: true
        )
        for flow in flows {
            bench.end(flow)
        }
        #expect(bench.core.ended.count == 2)
        #expect(bench.core.counts.farEndsUnsettled.roomLimit == 1)
        bench.pass(10)
        #expect(flows.map { bench.isFarEndKept($0) } == [true, false, false])
        #expect(bench.core.asks.isEmpty)
    }

    /// Nothing is asked any longer, so what is stored on a provisional answer stays and is counted.
    @Test func `quitting counts what no signature settled`() {
        var (bench, flows) = CoreBench.handedOver(
            .renamed(10, signedAt: 200), .renamed(11, signedAt: 200), .app(12), isStored: true
        )
        bench.end(flows[0])
        bench.quit()
        #expect(flows.map { bench.isFarEndKept($0) } == [true, true, true])
        #expect(bench.core.counts.farEndsUnsettled.quitting == 2)
    }

    /// A process that is gone is not read again. Before it was handed over, after it, and after its end.
    @Test func `a program that was gone before its signature was read is counted`() {
        var process = MadeProcess.renamed(10, signedAt: nil)
        process.exitAt = 109
        var gone = MadeProcess.renamed(11, signedAt: nil)
        gone.exitAt = 106
        var other = process
        other.pid = 12
        var (bench, flows) = CoreBench.handedOver(process, gone, other, isStored: true)
        #expect(bench.core.counts.farEndsUnsettled.unsigned == 1)
        bench.end(flows[0])
        bench.pass(10)
        bench.commit()
        #expect(bench.core.counts.farEndsUnsettled.unsigned == 3)
        #expect(flows.map { bench.isFarEndKept($0) } == [true, true, true])
        #expect(bench.core.ended.isEmpty)
    }

    /// It proves nothing of who made the program, but it was read, and no other will come.
    @Test func `a signature that does not lead to Apple settles it too`() {
        var process = MadeProcess(pid: 10, signedAt: 110)
        process.signing = MadeProcess.signature("com.example.tool", team: nil, validity: .validWithoutAppleAnchor)
        var known = process
        known.pid = 11
        known.signedAt = 0
        var (bench, flows) = CoreBench.handedOver(process, known, isStored: true)
        #expect(bench.core.counts.farEndsKept.byPath == 2)
        bench.end(flows[0])
        bench.pass(10)
        #expect(bench.core.ended.isEmpty)
        #expect(bench.core.counts.farEndsUnsettled == FlowCounts.FarEndsUnsettled())
    }

    // MARK: - What lets go of them

    /// The final answer of a connection that is over changes nothing of it, and nothing is asked any longer.
    @Test func `one that is over is not revised when it is no browser's`() {
        var process = MadeProcess(pid: 10, signedAt: 110)
        var (bench, flows) = CoreBench.handedOver(process, isStored: true)
        bench.end(flows[0])
        #expect(bench.core.ended.count == 1)
        bench.pass(10)
        bench.commit()
        #expect(bench.core.ended.isEmpty)
        #expect(bench.core.asks.isEmpty)
        #expect(bench.core.counts.revisions == 0)
        #expect(bench.isFarEndKept(flows[0]) == true)
        #expect(bench.row(flows[0])?.attribution.joinFlags == .provisional)
        #expect(bench.core.counts.farEndsUnsettled == FlowCounts.FarEndsUnsettled())
        // Nor is one remembered whose answer was final when it was handed over.
        process.signedAt = 0
        bench.add(process)
        let later = MadeFlow(2, process, at: bench.now)
        bench.look(.appeared(later.record()))
        bench.pass(1)
        bench.end(later)
        #expect(bench.core.ended.isEmpty)
    }

    @Test func `an erase forgets them`() {
        var (bench, flows) = CoreBench.handedOver(.renamed(10, signedAt: 110), isStored: true)
        bench.end(flows[0])
        bench.core.streamEnded(.sampling)
        bench.sink.erase()
        bench.core.erase(at: bench.moment)
        #expect(bench.core.ended.isEmpty)
        bench.pass(10)
        #expect(bench.core.queue.items.isEmpty)
        #expect(bench.core.counts.farEndsTakenBack == .of())
    }

    /// The store clears by actor, so what is remembered of that actor needs nothing more.
    @Test func `those the store clears are forgotten`() {
        var app = MadeProcess.app(10)
        app.signedAt = 110
        var (bench, flows) = CoreBench.handedOver(app, isStored: true)
        bench.end(flows[0])
        bench.commit()
        #expect(bench.core.ended.count == 1)
        bench.core.use(BrowserList(bundlePaths: [ObservedString("/Applications/Example.app")], signatures: []))
        bench.takeSteps()
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(bench.core.ended.isEmpty)
        bench.pass(10)
        #expect(bench.core.counts.revisions == 0)
    }

    /// The new list has a program of that name, so while its signature is not known it could be the one.
    @Test func `those a new list clears in the queue are forgotten`() {
        var (bench, flows) = CoreBench.handedOver(.renamed(10, signedAt: 110))
        bench.end(flows[0])
        #expect(bench.core.ended.count == 1)
        bench.core.use(BrowserList(bundlePaths: [], signatures: [BrowserSignature(
            teamIdentifier: "EXAMPLEWEB", signingIdentifier: "com.example.web-helper", programName: "renamed"
        )]))
        bench.takeSteps()
        #expect(bench.core.ended.isEmpty)
        bench.pass(20)
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(!bench.wasFarEndStored(flows[0]))
        #expect(bench.core.counts.revisions == 0)
        #expect(bench.core.counts.farEndsTakenBack == .of())
    }

    /// The store does not take a connection's first record. Nothing of it is remembered anywhere.
    @Test func `one the store refuses is forgotten everywhere`() {
        for (process, isListed) in [(MadeProcess.renamed(10, signedAt: 110), false), (.browser(10), true)] {
            for isOver in [false, true] {
                var (bench, flows) = CoreBench.handedOver(process)
                if isOver {
                    bench.end(flows[0])
                }
                #expect((bench.core.tail.farEnd(of: flows[0].id) != nil) == isListed)
                // First with what else the batch says, then with its end, if that waits too, and then alone.
                bench.sink.failures = Array(repeating: .refused, count: isOver ? 3 : 2)
                bench.commit()
                #expect(bench.core.counts.changesRefused == 1)
                #expect(bench.row(flows[0]) == nil)
                #expect(bench.core.tail.farEnd(of: flows[0].id) == nil)
                #expect(bench.core.ended.isEmpty)
                bench.pass(20)
                #expect(bench.core.counts.farEndsTakenBack == .of())
                #expect(bench.sink.refusals.isEmpty)
            }
        }
    }
}
