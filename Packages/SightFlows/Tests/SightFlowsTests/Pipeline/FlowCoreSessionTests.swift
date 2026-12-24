// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// An agent's or a bot's session is a browser's when the program it was recognized by is one: then where it connects is
/// never handed to the store, whatever program of it connects (store.md §15.8).
struct FlowCoreSessionTests {
    // MARK: - Whose it is

    /// A tool, the listed browser itself, and a copy of the listed program.
    @Test(arguments: RootKind.allCases)
    func `whose a session's connections are its root says, and not the program that connects`(kind: RootKind) {
        var bench = CoreBench()
        let processes = [kind.process(10), kind.process(11, .browser(11)), kind.process(12, .renamed(12))]
        for process in processes {
            bench.add(process)
        }
        bench.tick()
        bench.subscribe()
        bench.subscribeToSessions()
        let flows = processes.enumerated().map { MadeFlow($0.offset + 1, $0.element) }
        for flow in flows {
            bench.send(.appeared(flow.record()))
        }
        bench.look()
        bench.pass(1)
        bench.commit()
        for flow in flows {
            #expect(bench.isFarEndKept(flow) == !kind.isBrowsers)
            #expect(bench.wasFarEndStored(flow) == !kind.isBrowsers)
            #expect(bench.row(flow)?.attribution.rootProgram == FlowRootProgram(kind.program, of: kind.root))
            #expect((bench.core.tail.farEnd(of: flow.id) != nil) == kind.isBrowsers)
        }
        #expect(bench.core.counts.farEndsKept.inSession == (kind.isBrowsers ? 0 : 3))
        #expect(bench.core.counts.farEndsNotKept.browser == (kind.isBrowsers ? 3 : 0))
        #expect(bench.core.counts.farEndsNotKept.lost == 0)
    }

    // MARK: - A root whose signature is late

    /// Every process of the session waits for it, and is written by what it says.
    @Test(arguments: RootKind.allCases)
    func `a connection is held until its root's signature is known`(kind: RootKind) {
        var (bench, flows) = CoreBench.handedOver(kind.process(10, root: kind.unsigned))
        // An app that opens web links is one's whatever its signature will say.
        #expect(bench.core.waiting.count == (kind == .toldOpener ? 0 : 1))
        bench.pass(4)
        #expect(bench.core.waiting.count == (kind == .toldOpener ? 0 : 1))
        bench.add(kind.process(10))
        bench.pass(6)
        #expect(bench.core.waiting.isEmpty)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == !kind.isBrowsers)
        #expect(bench.wasFarEndStored(flows[0]) == !kind.isBrowsers)
        #expect(bench.row(flows[0])?.attribution.rootProgram?.signing.isKnown == true)
        #expect(bench.core.asks.isEmpty)
    }

    /// What was not kept stays so. What the root's program is is still learned, for the store to go by.
    @Test func `a root signed after the longest wait has lost where its session went`() throws {
        let kind = RootKind.agent
        var (bench, flows) = CoreBench.handedOver(kind.process(10, root: kind.unsigned))
        bench.pass(15)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(bench.core.counts.farEndsNotKept.timeLimit == 1)
        #expect(bench.core.counts.farEndsNotKept.rootNotKnown == 0, "its path is known")
        #expect(bench.row(flows[0])?.attribution.joinFlags == [.afterWait, .provisional])
        bench.add(kind.process(10))
        bench.pass(6)
        bench.commit()
        let row = try #require(bench.row(flows[0]))
        #expect(row.facts.isFarEndNotKept)
        #expect(row.attribution.joinFlags == .revised)
        #expect(row.attribution.rootProgram == FlowRootProgram(kind.program, of: kind.root))
        #expect(bench.core.asks.isEmpty)
    }

    // MARK: - A root that is not known

    /// What ends the wait for a program that is not known.
    enum End: CaseIterable {
        case time, room, quitting
    }

    /// An answer without the root's program settles nothing. The connection is held like any other whose question is
    /// open, and is counted apart whatever ended the wait.
    @Test(arguments: End.allCases)
    func `a session whose root is not known keeps nothing, and is counted apart`(end: End) {
        let process = RootKind.agent.process(10, root: .notKnown)
        var (bench, flows) = CoreBench.handedOver(process, limits: FlowLimits(held: end == .room ? 1 : 1000))
        bench.pass(8)
        #expect(bench.core.waiting.count == 1)
        #expect(bench.core.counts.farEndsNotKept.lost == 0)
        switch end {
        case .time: bench.pass(7)
        case .room: bench.send(.appeared(MadeFlow(2, .app(11), at: 106).record()))
        case .quitting: bench.quit()
        }
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(bench.row(flows[0])?.attribution.session == process.session)
        var expected = FlowCounts.FarEndsNotKept()
        expected.rootNotKnown = 1
        #expect(bench.core.counts.farEndsNotKept == expected)
        #expect(expected.lost == 1)
    }

    /// The seam's answer is about one process and may not know what the feed says of the session.
    @Test(arguments: RootKind.allCases)
    func `what the feed says of a session's program is enough`(kind: RootKind) {
        var (bench, flows) = CoreBench.handedOver(kind.process(10, root: .notKnown))
        bench.pass(3)
        #expect(bench.core.waiting.count == 1)
        bench.tell(.opened(kind.session(), at: CoreBench.streamTime(110)))
        bench.pass(1)
        #expect(bench.core.waiting.isEmpty)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == !kind.isBrowsers)
        #expect(bench.row(flows[0])?.attribution.rootProgram == FlowRootProgram(kind.program, of: kind.root))
        #expect(bench.core.counts.farEndsNotKept.lost == 0)
    }

    // MARK: - An answer that knows less than the last

    /// The first answer knew the program. The final one, for the process's own signature, comes when the engine keeps
    /// the session no more. It is no news of the session, so it takes nothing back and nothing is forgotten.
    @Test(arguments: FlowCoreTakeBackTests.Place.allCases)
    func `an answer that does not know the program takes nothing back`(place: FlowCoreTakeBackTests.Place) throws {
        let kind = RootKind.agent
        var (bench, flows) = CoreBench.handedOver(kind.process(10, signedAt: 110), isStored: place.isStored)
        #expect(bench.core.counts.farEndsKept.inSession == 1)
        if place.isOver {
            bench.end(flows[0])
        }
        bench.add(kind.process(10, root: .notKnown, signedAt: 110))
        bench.pass(CoreBench.settled - bench.now)
        bench.commit()
        let row = try #require(bench.row(flows[0]))
        #expect(!row.facts.isFarEndNotKept)
        #expect(row.attribution.rootProgram == FlowRootProgram(kind.program, of: kind.root))
        // One that is stored and over keeps the answer it was stored with.
        #expect(row.attribution.joinFlags == (place == .storedEnded ? .provisional : place.isStored ? .revised : []))
        #expect(bench.core.counts.farEndsTakenBack == FlowCounts.FarEndsTakenBack())
        #expect(bench.core.ended.isEmpty)
        #expect(bench.core.asks.isEmpty)
        #expect(bench.sink.refusals.isEmpty)
    }

    /// It was written under its own name, which is known by now to be wrong. Whose session it is of is known and what
    /// that session is is not, so in doubt less is kept, open or over.
    @Test(arguments: FlowCoreTakeBackTests.Place.allCases)
    func `a far end kept under another name goes when the session's program is not known`(
        place: FlowCoreTakeBackTests.Place
    ) {
        var (bench, flows) = CoreBench.handedOver(MadeProcess(pid: 10, signedAt: 110), isStored: place.isStored)
        #expect(bench.core.counts.farEndsKept.byPath == 1)
        if place.isOver {
            bench.end(flows[0])
        }
        bench.add(RootKind.agent.process(10, root: .notKnown, signedAt: 110))
        bench.pass(CoreBench.settled - bench.now)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(bench.wasFarEndStored(flows[0]) == place.isStored)
        #expect(bench.core.counts.farEndsTakenBack == (place.isStored ? .of(after: 1) : .of(before: 1)))
        #expect(bench.sink.refusals.isEmpty)
    }

    /// A program with its final answer, whose record waits, turns out to run in a session. That the session is a
    /// browser's counts for the record; that nothing is known of the session does not.
    @Test(arguments: [(RootKind.agent, false), (.listed, false), (.toldOpener, false), (.agent, true)])
    func `what had its final answer goes only for a session that is a browser's`(kind: RootKind, isUnknown: Bool) {
        var (bench, flows) = CoreBench.handedOver(MadeProcess(pid: 10))
        #expect(bench.core.queue.items.compactMap(\.opening?.attribution.joinFlags) == [[]])
        bench.add(kind.process(10, root: isUnknown ? .notKnown : nil))
        flows.append(MadeFlow(2, MadeProcess(pid: 10), at: 107))
        bench.look(.appeared(flows[1].record()))
        bench.pass(5)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == !kind.isBrowsers)
        #expect(bench.wasFarEndStored(flows[0]) == !kind.isBrowsers)
        #expect(bench.isFarEndKept(flows[1]) == (isUnknown ? nil : !kind.isBrowsers))
        #expect(bench.sink.refusals.isEmpty)
    }

    /// The same beside a connection that waits for its answer, while the first one's record waits to be written or a
    /// write of it is under way that fails. The one that waited goes, and the other stays whose it is.
    @Test(arguments: [false, true])
    func `what had its final answer stays though one that had none goes`(isBeingWritten: Bool) {
        var (bench, flows) = CoreBench.handedOver(MadeProcess(pid: 10))
        if isBeingWritten {
            bench.storeAnswers = false
            bench.commit()
        }
        // The process has gone on into another program, whose signature is still to come.
        bench.add(MadeProcess(pid: 10, path: "/opt/example/bin/other-tool", signedAt: 110))
        flows.append(MadeFlow(2, MadeProcess(pid: 10), at: 107))
        bench.look(.appeared(flows[1].record()))
        bench.pass(1)
        #expect(bench.core.open.provisional(of: MadeProcess(pid: 10).key) == [flows[1].id])
        bench.add(RootKind.agent.process(10, root: .notKnown, signedAt: 110))
        bench.pass(CoreBench.settled - bench.now)
        bench.sink.failures = [isBeingWritten ? .writeFailed : nil]
        bench.answerStore()
        bench.pass(20)
        bench.commit()
        #expect(flows.map { bench.isFarEndKept($0) } == [true, false])
        #expect(bench.core.counts.farEndsTakenBack == .of(before: 1))
        #expect(bench.sink.refusals.isEmpty)
    }

    /// The program's own answer, first an agent's and then a browser's session's, as when the root of a session within
    /// a session is found late: the browser counts though that answer is not the final one.
    @Test(arguments: FlowCoreTakeBackTests.Place.allCases)
    func `a session that is a browser's counts though the answer is not final`(place: FlowCoreTakeBackTests.Place) {
        var (bench, flows) = CoreBench.handedOver(
            RootKind.agent.process(10, signedAt: 200), isStored: place.isStored
        )
        if place.isOver {
            bench.end(flows[0])
        }
        bench.add(RootKind.toldOpener.process(10, root: RootKind.toldOpener.unsigned, signedAt: 200))
        bench.pass(CoreBench.settled - bench.now)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(bench.wasFarEndStored(flows[0]) == place.isStored)
        #expect(bench.row(flows[0])?.attribution.session == RootKind.toldOpener.root)
        #expect(bench.sink.refusals.isEmpty)
    }
}
