// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// A program first taken for no browser's turns out to be one's: where it went is never handed to the store from then
/// on, and what the store has is cleared, whether the connection is open or over (store.md §15.9).
struct FlowCoreTakeBackTests {
    /// Where a connection is when its program's signature shows whose it is.
    enum Place: CaseIterable, CustomTestStringConvertible {
        case waitingOpen, waitingEnded, storedOpen, storedEnded

        var isStored: Bool {
            self == .storedOpen || self == .storedEnded
        }

        var isOver: Bool {
            self == .waitingEnded || self == .storedEnded
        }

        var testDescription: String {
            "\(isStored ? "stored" : "waiting to be written"), \(isOver ? "over" : "open")"
        }
    }

    // MARK: - The signature comes

    @Test(arguments: Place.allCases)
    func `a browser's far end is not stored from the moment its signature is known`(place: Place) throws {
        var (bench, flows) = CoreBench.handedOver(.renamed(10, signedAt: 110), isStored: place.isStored)
        let flow = flows[0]
        #expect(bench.core.counts.farEndsKept.byPath == 1)
        #expect(bench.isFarEndKept(flow) == (place.isStored ? true : nil))
        if place.isOver {
            bench.pass(1)
            bench.end(flow)
        } else {
            bench.look(.updated(flow.record(lastSeen: 107, sighted: false)))
        }
        bench.pass(CoreBench.settled - bench.now)
        // What the store has is cleared at once, not at the next commit.
        #expect(bench.core.queue.items.isEmpty)
        let row = try #require(bench.row(flow))
        #expect(row.facts.isFarEndNotKept)
        #expect(row.isOpen == !place.isOver)
        #expect(row.attribution.joinFlags == .revised)
        #expect(row.attribution.process?.signing.value == MadeProcess.renamed(10).signing)
        #expect(bench.wasFarEndStored(flow) == place.isStored)
        #expect(bench.core.counts.farEndsTakenBack == (place.isStored ? .of(after: 1) : .of(before: 1)))
        #expect(bench.core.counts.farEndsUnsettled == FlowCounts.FarEndsUnsettled())
        #expect(bench.core.ended.isEmpty)
        if !place.isOver {
            bench.end(flow)
            bench.commit()
            #expect(bench.isFarEndKept(flow) == false)
        }
        #expect(bench.sink.refusals.isEmpty)
        #expect(bench.core.counts.changesRefused == 0)
    }

    /// The signature comes while the write that holds the first record is under way. If the store takes it, the
    /// revision clears it; if it does not, what is tried again says nothing of where the connection goes.
    @Test(arguments: [nil, .writeFailed, .refused] as [FlowSinkError?], [false, true])
    func `what is being written is put right after it`(failure: FlowSinkError?, isOver: Bool) {
        var (bench, flows) = CoreBench.handedOver(.renamed(10, signedAt: 110), .app(11))
        bench.storeAnswers = false
        bench.commit()
        #expect(bench.stepUnderWay != nil)
        if isOver {
            bench.end(flows[0])
        }
        bench.pass(CoreBench.settled - bench.now)
        #expect(bench.core.counts.farEndsTakenBack == .of(after: 1))
        #expect(bench.core.queue.items.first?.opensWithFarEnd == true, "it is being written")
        bench.sink.failures = [failure]
        bench.answerStore()
        bench.pass(20)
        bench.commit()
        #expect(flows.map { bench.isFarEndKept($0) } == [false, true])
        #expect(bench.row(flows[0])?.isOpen == !isOver)
        #expect(bench.wasFarEndStored(flows[0]) == (failure == nil))
        #expect(bench.core.counts.farEndsTakenBack == (failure == nil ? .of(after: 1) : .of(before: 1)))
        #expect(bench.sink.refusals.isEmpty)
        #expect(bench.core.counts.changesRefused == 0)
    }

    /// The process is an agent's by the first answer and a browser's by the next, whose signature is still to come. It
    /// is not waited for.
    @Test(arguments: [false, true], [false, true])
    func `an answer that names a browser counts though it is not final`(isStored: Bool, isOver: Bool) {
        var process = MadeProcess.browser(10)
        process.signedAt = nil
        process.session = Fixture.root
        var (bench, flows) = CoreBench.handedOver(process, isStored: isStored)
        #expect(bench.core.counts.farEndsKept.inSession == 1)
        if isOver {
            bench.end(flows[0])
        }
        process.session = nil
        bench.add(process)
        bench.pass(CoreBench.settled - bench.now)
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(bench.row(flows[0])?.attribution.joinFlags == .revised)
        #expect(bench.row(flows[0])?.attribution.actor.key == ActorKey(of: process.actor))
        #expect(bench.wasFarEndStored(flows[0]) == isStored)
        #expect(bench.core.asks.isEmpty || isOver, "nothing is left to learn")
        #expect(bench.sink.refusals.isEmpty)
    }

    /// Only a browser that is named counts before the final answer. What only may be one waits for it.
    @Test func `an answer that settles nothing takes nothing back`() {
        var process = MadeProcess(pid: 10, signedAt: nil)
        var (bench, flows) = CoreBench.handedOver(process, isStored: true)
        process.path = "/opt/copy/web-helper"
        bench.add(process)
        bench.pass(10)
        #expect(bench.isFarEndKept(flows[0]) == true)
        #expect(bench.core.counts.revisions == 0)
        process.signedAt = 0
        bench.add(process)
        bench.pass(5)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == true)
        #expect(bench.row(flows[0])?.attribution.joinFlags == .revised)
    }

    /// The store takes nothing and the queue is full. What a browser's connection says of where it went goes from the
    /// queue all the same, and the revisions that clear what is stored do not wait for room.
    @Test func `a far end is taken back though the queue has no room`() {
        var (bench, stored) = CoreBench.handedOver(
            .renamed(10, signedAt: 110), limits: FlowLimits(queue: 6), isStored: true
        )
        bench.storeAnswers = false
        let waits = MadeFlow(2, .renamed(10), at: 107)
        bench.look(.appeared(waits.record()))
        bench.pass(1)
        var second = 108.0
        while bench.core.room > 0 {
            bench.look(.updated(stored[0].record(lastSeen: second)))
            bench.pass(0.1)
            second += 0.1
        }
        bench.pass(CoreBench.settled - bench.now)
        #expect(bench.core.room == -2)
        #expect(!bench.core.canRead(.sampling))
        bench.answerStore()
        #expect((stored + [waits]).map { bench.isFarEndKept($0) } == [false, false])
        #expect(!bench.wasFarEndStored(waits))
        #expect(bench.core.canRead(.sampling))
        #expect(bench.sink.refusals.isEmpty)
    }

    /// A program joins the list by its signature. Its connection waits to be written with an answer from before the
    /// signature, and the final one behind it.
    @Test func `a first record goes out as its revision says when the list changes`() {
        var (bench, flows) = CoreBench.handedOver(.renamed(10, signedAt: 110))
        bench.core.use(BrowserList(bundlePaths: [], signatures: []))
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == true)
        let waits = MadeFlow(2, .renamed(10), at: 107)
        bench.look(.appeared(waits.record()))
        bench.pass(1)
        bench.pass(CoreBench.settled - bench.now)
        #expect(bench.core.queue.items.count == 3)
        bench.core.use(MadeProcess.browsers)
        bench.commit()
        #expect(!bench.wasFarEndStored(waits))
        #expect((flows + [waits]).map { bench.isFarEndKept($0) } == [false, false])
        #expect(bench.sink.refusals.isEmpty)
    }
}
