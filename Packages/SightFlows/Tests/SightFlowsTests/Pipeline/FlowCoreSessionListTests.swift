// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// A new list says that a session is a browser's which was none: where it went goes from the store, from what waits and
/// from what is remembered, by the program of its root alone (store.md §15.9).
struct FlowCoreSessionListTests {
    /// Where a connection is when the list changes. Its process's own answer is final, but where it says not.
    enum Place: CaseIterable {
        case held, waiting, waitingOver, beingWritten, stored, storedWithNews, storedOver, provisionalOver
    }

    private static let nothing = BrowserList(bundlePaths: [], signatures: [])

    /// One connection of a session for each place, in the order of the places, as of the moment before the change.
    /// Those that are being written are written by the step under way.
    private static func bench(_ kind: RootKind) -> (bench: CoreBench, flows: [Place: MadeFlow]) {
        var bench = CoreBench(browsers: nothing)
        let tool = kind.process(10)
        let slow = kind.process(11, signedAt: 1000)
        var late = kind.process(12)
        late.knownAt = 1000
        bench.add(tool, slow, late)
        bench.tick()
        bench.subscribe()
        bench.subscribeToSessions([kind.session()])
        let flows = Dictionary(uniqueKeysWithValues: Place.allCases.enumerated().map { number, place in
            let process = place == .held ? late : place == .provisionalOver ? slow : tool
            return (place, MadeFlow(number + 1, process))
        })
        func of(_ places: Place...) -> [MadeFlow] {
            places.compactMap { flows[$0] }
        }
        for flow in of(.stored, .storedWithNews, .storedOver, .provisionalOver) {
            bench.send(.appeared(flow.record()))
        }
        bench.look()
        bench.pass(1)
        for flow in of(.storedOver, .provisionalOver) {
            bench.send(.ended(flow.record(end: 1)))
        }
        bench.look()
        bench.commit()
        for flow in of(.beingWritten) {
            bench.send(.appeared(flow.record(lastSeen: 1)))
        }
        bench.look()
        bench.pass(1)
        bench.storeAnswers = false
        bench.commit()
        for flow in of(.held, .waiting, .waitingOver) {
            bench.send(.appeared(flow.record(lastSeen: 2)))
        }
        bench.look()
        bench.pass(1)
        for flow in of(.waitingOver) {
            bench.send(.ended(flow.record(lastSeen: 2, end: 3)))
        }
        for flow in of(.storedWithNews) {
            bench.send(.updated(flow.record(lastSeen: 3, sighted: false)))
        }
        bench.look()
        return (bench, flows)
    }

    /// What of the store's batches after the first ones says where a connection goes.
    private static func farEnds(_ bench: CoreBench, after count: Int) -> Int {
        bench.sink.batches.dropFirst(count).flatMap(\.changes).count { change in
            switch change {
            case let .opened(opening): !opening.facts.isFarEndNotKept
            case let .updated(facts): !facts.isFarEndNotKept
            case let .revised(revision): revision.keepsFarEnd
            case .endedInsideGap: false
            }
        }
    }

    /// The write under way is taken, or fails and waits again.
    @Test(arguments: RootKind.allCases, [nil, .writeFailed] as [FlowSinkError?])
    func `a session that a new list names loses where it went, everywhere`(
        kind: RootKind,
        failure: FlowSinkError?
    ) throws {
        var (bench, flows) = Self.bench(kind)
        #expect(bench.stepUnderWay != nil)
        #expect(bench.core.waiting.count == 1)
        #expect(bench.core.ended.count == 1)
        #expect(bench.core.queue.items.count { $0.opening == nil && $0.connection == flows[.storedWithNews]?.id } == 1)
        let written = bench.sink.batches.count
        bench.core.use(MadeProcess.browsers)
        bench.sink.failures = [failure]
        bench.answerStore()
        bench.pass(20)
        bench.commit()
        #expect(bench.sink.browsers == MadeProcess.browsers)
        for (place, flow) in flows where place != .held {
            #expect(bench.isFarEndKept(flow) == !kind.isBrowsers, "\(place)")
        }
        #expect(flows[.held].map { bench.isFarEndKept($0) } == false, "nothing was known of its process")
        // Only the batch that was under way by the list before may have said it, when the store took it.
        if kind.isBrowsers {
            #expect(Self.farEnds(bench, after: written) == (failure == nil ? 1 : 0))
            // An answer that comes once the store has cleared them by the list finds nothing left to put right. After
            // a write that failed it comes before.
            #expect(bench.core.counts.farEndsTakenBack.afterStored == (failure == nil ? 0 : 1))
        }
        // Their later records are held in memory from the first one on.
        for place in [Place.waiting, .stored, .storedWithNews] {
            let flow = try #require(flows[place])
            bench.look(.updated(flow.record(lastSeen: 24)))
            bench.commit()
            #expect(bench.isFarEndKept(flow) == !kind.isBrowsers, "\(place)")
            #expect((bench.core.tail.farEnd(of: flow.id) != nil) == kind.isBrowsers, "\(place)")
        }
        #expect(bench.sink.refusals.isEmpty)
        #expect(bench.core.counts.changesRefused == 0)
    }

    /// It was stored under its program's name, and a later answer gave it to a session that was no browser's then. A
    /// new list is asked about it by whose it is by now, or its later records would go on saying where it goes.
    @Test(arguments: RootKind.allCases)
    func `a connection that an answer gave to a session goes with that session`(kind: RootKind) {
        var (bench, flows) = CoreBench.handedOver(MadeProcess(pid: 10, signedAt: 110), isStored: true)
        bench.core.use(Self.nothing)
        bench.add(kind.process(10, signedAt: 110))
        bench.pass(CoreBench.settled - bench.now)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == true)
        #expect(bench.row(flows[0])?.attribution.session == kind.root)
        bench.core.use(MadeProcess.browsers)
        bench.tick()
        let written = bench.sink.batches.count
        bench.look(.updated(flows[0].record(lastSeen: bench.now)))
        bench.commit()
        #expect(bench.sink.batches.count == written + 1)
        #expect(Self.farEnds(bench, after: written) == (kind.isBrowsers ? 0 : 1))
        #expect((bench.core.tail.farEnd(of: flows[0].id) != nil) == kind.isBrowsers)
        #expect(bench.isFarEndKept(flows[0]) == !kind.isBrowsers)
        #expect(bench.sink.refusals.isEmpty)
    }

    /// It waits to be written under the session that a first answer gave it, and the final one gives it to another,
    /// which is no browser's. A new list that names the first session takes nothing from it, nor from a later record of
    /// it that waits beside it.
    @Test(arguments: [false, true])
    func `what waits goes with the session its final answer gave it, and not with the first`(hasLaterRecord: Bool) {
        var bench = CoreBench(browsers: Self.nothing)
        bench.add(RootKind.toldOpener.process(10, signedAt: 110))
        bench.tick()
        bench.subscribe()
        bench.subscribeToSessions()
        bench.pass(106)
        let flow = MadeFlow(1, MadeProcess(pid: 10), at: 106)
        bench.look(.appeared(flow.record()))
        bench.pass(1)
        if hasLaterRecord {
            bench.look(.updated(flow.record(lastSeen: 107, sighted: false)))
        }
        #expect(bench.core.queue.items.count { $0.connection == flow.id } == (hasLaterRecord ? 2 : 1))
        bench.add(RootKind.agent.process(10, signedAt: 110))
        bench.pass(CoreBench.settled - bench.now)
        #expect(bench.row(flow) == nil, "it still waits")
        bench.core.use(MadeProcess.browsers)
        bench.tick()
        bench.commit()
        #expect(bench.row(flow)?.attribution.session == RootKind.agent.root)
        #expect(bench.isFarEndKept(flow) == true)
        #expect(Self.farEnds(bench, after: 0) == (hasLaterRecord ? 2 : 1), "each record says it")
        #expect(bench.core.counts.farEndsTakenBack == FlowCounts.FarEndsTakenBack())
        #expect(bench.sink.refusals.isEmpty)
    }

    /// The other way round nothing comes back, and the session's next connection is kept.
    @Test func `a session that leaves the list is stored with where it goes from its next connection on`() {
        let kind = RootKind.listed
        var (bench, flows) = CoreBench.handedOver(kind.process(10), isStored: true)
        bench.core.use(Self.nothing)
        flows.append(MadeFlow(2, kind.process(10), at: 107))
        bench.look(.updated(flows[0].record(lastSeen: 107, sighted: false)), .appeared(flows[1].record()))
        bench.pass(1)
        bench.commit()
        #expect(flows.map { bench.isFarEndKept($0) } == [false, true])
        #expect(bench.sink.refusals.isEmpty)
    }
}
