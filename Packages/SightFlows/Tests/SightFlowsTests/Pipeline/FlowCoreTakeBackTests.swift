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
        // What the store has is cleared at once, not at the next commit. What waits is put right where it waits, and
        // needs no revision.
        #expect(bench.core.queue.items.isEmpty == place.isStored)
        #expect(bench.isFarEndKept(flow) == (place.isStored ? false : nil))
        #expect(!bench.core.queue.items.contains { $0.opensWithFarEnd || $0.takesBackFarEnd })
        bench.commit()
        let row = try #require(bench.row(flow))
        #expect(row.facts.isFarEndNotKept)
        #expect(row.isOpen == !place.isOver)
        #expect(row.attribution.joinFlags == (place.isStored ? .revised : []))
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
        if failure == nil {
            #expect(bench.isFarEndKept(flows[0]) == false, "at once, and not at the next commit")
        }
        bench.pass(20)
        bench.commit()
        #expect(flows.map { bench.isFarEndKept($0) } == [false, true])
        #expect(bench.row(flows[0])?.isOpen == !isOver)
        #expect(bench.wasFarEndStored(flows[0]) == (failure == nil))
        #expect(bench.core.counts.farEndsTakenBack == (failure == nil ? .of(after: 1) : .of(before: 1)))
        #expect(bench.sink.refusals.isEmpty)
        #expect(bench.core.counts.changesRefused == 0)
    }

    /// Once a minute the store is told only how far each run was read. The answer comes while it is, and whether the
    /// store takes that or refuses it, the clearing is the next thing it is asked for.
    @Test(arguments: [nil, .refused] as [FlowSinkError?])
    func `what is stored is cleared right after a write that holds no change`(failure: FlowSinkError?) {
        var (bench, flows) = CoreBench.handedOver(.renamed(10, signedAt: 181), isStored: true)
        bench.pass(179 - bench.now)
        bench.storeAnswers = false
        bench.pass(1)
        guard case let .write(batch) = bench.stepUnderWay else {
            Issue.record("no write is under way")
            return
        }
        #expect(batch.changes.isEmpty)
        bench.pass(6)
        #expect(bench.core.counts.farEndsTakenBack == .of(after: 1))
        #expect(bench.isFarEndKept(flows[0]) == true)
        bench.sink.failures = [failure]
        bench.answerStore()
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(bench.core.counts.changesRefused == (failure == nil ? 0 : 1))
    }

    /// Much is stored of one program, and the store takes long over each far end it clears. So other writes may come in
    /// between, and no regular commit is waited for: the next is at 120.
    @Test func `many far ends are taken back in short batches, one right after the other`() {
        var (bench, flows) = CoreBench.handedOver(.renamed(10, signedAt: 110), limits: FlowLimits(clearings: 5))
        flows += (2 ... 23).map { MadeFlow($0, .renamed(10), at: 107) }
        for flow in flows.dropFirst() {
            bench.send(.appeared(flow.record()))
        }
        bench.look()
        bench.pass(1)
        bench.commit()
        #expect(flows.allSatisfy { bench.isFarEndKept($0) == true })
        let written = bench.sink.batches.count
        bench.pass(CoreBench.settled - bench.now)
        #expect(bench.sink.batches.dropFirst(written).map(\.changes.count) == [5, 5, 5, 5, 3])
        #expect(flows.allSatisfy { bench.isFarEndKept($0) == false })
    }

    /// The final answer says no more than that it may be a browser's: a program of a listed one's name, gone before its
    /// signature was read. In doubt less is kept, open or over.
    @Test(arguments: Place.allCases)
    func `a final answer that leaves it open takes the far end back`(place: Place) {
        var process = MadeProcess(pid: 10, signedAt: nil)
        var (bench, flows) = CoreBench.handedOver(process, isStored: place.isStored)
        #expect(bench.core.counts.farEndsKept.byPath == 1)
        if place.isOver {
            bench.end(flows[0])
        }
        process.path = "/opt/copy/web-helper"
        process.exitAt = 109
        bench.add(process)
        bench.pass(CoreBench.settled - bench.now)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(bench.wasFarEndStored(flows[0]) == place.isStored)
        #expect(bench.core.counts.farEndsTakenBack == (place.isStored ? .of(after: 1) : .of(before: 1)))
        #expect(bench.core.counts.farEndsUnsettled == FlowCounts.FarEndsUnsettled())
    }

    /// The process is an agent's by the first answer and a browser's by the next, whose signature is still to come. It
    /// is not waited for. The store takes one revision of a row, so one that is stored has had it; one that waited is
    /// written with an answer that is still provisional, and has its final one later.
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
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(bench.row(flows[0])?.attribution.joinFlags == (isStored ? .revised : .provisional))
        #expect(bench.row(flows[0])?.attribution.actor.key == ActorKey(of: process.actor))
        #expect(bench.wasFarEndStored(flows[0]) == isStored)
        #expect(bench.core.asks.isEmpty == (isStored || isOver), "whether something is left to learn")
        process.signedAt = 0
        bench.add(process)
        bench.pass(6)
        bench.commit()
        #expect(bench.row(flows[0])?.attribution.joinFlags == (isStored || !isOver ? .revised : .provisional))
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(bench.core.asks.isEmpty)
        #expect(bench.core.counts.farEndsTakenBack == (isStored ? .of(after: 1) : .of(before: 1)))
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
        // The settled answer names a different path. The first program on the row cannot vouch for it.
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(bench.sink.farEndsLeftOut == 1)
        #expect(bench.row(flows[0])?.attribution.joinFlags == .revised)
    }

    /// The store takes nothing and the queue is full. What a browser's connection says of where it went goes from the
    /// queue all the same and takes no more room, and the revision that clears what is stored does not wait for any.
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
        #expect(bench.core.room == -1)
        #expect(!bench.core.canRead(.sampling))
        bench.answerStore()
        #expect((stored + [waits]).map { bench.isFarEndKept($0) } == [false, false])
        #expect(!bench.wasFarEndStored(waits))
        #expect(bench.core.canRead(.sampling))
        #expect(bench.sink.refusals.isEmpty)
    }

    /// A program joins the list by its signature. One connection is stored, and its final answer waits as a revision;
    /// the other waits to be written, and has its final answer in its first record.
    @Test func `what waits goes out as the list says when it changes`() {
        var (bench, flows) = CoreBench.handedOver(.renamed(10, signedAt: 110))
        bench.core.use(BrowserList(bundlePaths: [], signatures: []))
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == true)
        let waits = MadeFlow(2, .renamed(10), at: 107)
        bench.look(.appeared(waits.record()))
        bench.pass(1)
        bench.pass(CoreBench.settled - bench.now)
        #expect(bench.core.queue.items.count == 2)
        #expect(bench.core.queue.items.compactMap(\.opening?.attribution.joinFlags) == [[]])
        bench.core.use(MadeProcess.browsers)
        bench.commit()
        #expect(!bench.wasFarEndStored(waits))
        #expect((flows + [waits]).map { bench.isFarEndKept($0) } == [false, false])
        #expect(bench.sink.refusals.isEmpty)
    }

    // MARK: - The store clears by itself

    /// The store looks for itself once a day, and the pipeline is not told: it goes on writing what it knows.
    @Test func `what the store cleared by itself goes on with its far end not kept, and is not refused`() {
        var (bench, flows) = CoreBench.handedOver(.app(13), isStored: true)
        let flow = flows[0]
        #expect(bench.isFarEndKept(flow) == true)
        bench.sink.clear(flow.id)
        bench.look(.updated(flow.record(lastSeen: 107, sighted: false)))
        bench.commit()
        #expect(bench.row(flow)?.facts.sighted == false)
        bench.pass(1)
        bench.end(flow)
        bench.commit()
        #expect(bench.row(flow)?.isOpen == false)
        #expect(bench.isFarEndKept(flow) == false)
        #expect(bench.sink.refusals.isEmpty)
        #expect(bench.core.counts.changesRefused == 0)
    }
}
