// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// The doubt after a change of registry file ends by itself (actors-and-agents §2, "When the doubt of a change ends"):
// a chain built afresh says it may be incomplete for the change only while the processes it rests on may have been
// read under the file used before.

/// A shell and an agent under it, resolved under the first file, then a change to `file` unless it is `nil`; the
/// world's clock is moved on after.
struct ChangedFile {
    var world = EngineWorld()
    var engine: Engine
    var applied = 0
    let shell: ProcessKey
    let agent: ProcessKey

    init(to file: AgentMatcher? = EngineRegistry.matcher(sequence: 2), limits: SessionEngineLimits = .init()) {
        engine = Engine.fixture(limits: limits)
        shell = world.start(600, .shell)
        agent = world.start(700, .agent, parent: shell)
        engine.run(world, from: &applied)
        if let file {
            engine.replaceRecognizer(file)
            engine.settle()
        }
        world.tick()
    }

    mutating func run() {
        engine.run(world, from: &applied)
    }
}

@Suite("Session engine: the doubt after a change of registry file ends")
struct SessionEngineChangeDoubtTests {
    static let notKnownToBeComplete = SessionChain(sessions: [], leftOut: 0, isComplete: false)

    @Test func `after a change, an agent whose whole walk started later reads complete; one under an older shell not`(
    ) throws {
        var run = ChangedFile()
        let fresh = run.world.start(800, .agent)
        let tool = run.world.start(801, .curl, parent: fresh)
        let underOld = run.world.start(802, .agent, parent: run.shell)
        run.run()

        let session = try #require(run.engine.session(fresh))
        #expect(session.chain == SessionChain.none)
        #expect(session.boundsAreKnown)
        #expect(run.engine.answer(for: tool)?.attribution.enclosing == SessionChain.none)
        #expect(run.engine.session(underOld)?.chain == Self.notKnownToBeComplete)
        // The session kept at the change says so for good.
        #expect(run.engine.session(run.agent)?.chain.isComplete == false)
        #expect(run.engine.memory.latestStartBeforeChange == run.agent.startMicroseconds)
    }

    @Test(arguments: [(Int64(0), false), (1, true)])
    func `an agent that started in the very microsecond of the latest process read before the change keeps the doubt`(
        after: Int64, complete: Bool
    ) {
        var run = ChangedFile()
        let start = run.agent.startMicroseconds - EngineWorld.boot + after
        let agent = run.world.start(800, .agent, startedAt: start)
        run.run()

        #expect(run.engine.session(agent)?.chain.sessions == [])
        #expect(run.engine.session(agent)?.chain.isComplete == complete)
    }

    @Test func `after a change, an answer of no session is in doubt if its walk stopped, and not for an older shell`() {
        var run = ChangedFile()
        let fresh = run.world.start(800, .curl)
        let underOld = run.world.start(801, .curl, parent: run.shell)
        let unknownParent = run.world.start(802, .curl, unknownParent: true)
        run.run()

        let doubts = [fresh, underOld, unknownParent].map { run.engine.answer(for: $0)?.mayHaveLostSession }
        #expect([fresh, underOld, unknownParent].allSatisfy { run.engine.answer(for: $0)?.attribution.session == nil })
        #expect(doubts == [false, false, true])
    }

    @Test func `after two changes, a session started between them is in doubt, and one started after both is not`() {
        var run = ChangedFile()
        let between = run.world.start(800, .agent)
        run.run()
        #expect(run.engine.session(between)?.chain == SessionChain.none)

        run.engine.replaceRecognizer(EngineRegistry.matcher(sequence: 3))
        run.engine.settle()
        run.world.tick()
        let below = run.world.start(801, .otherAgent, parent: between)
        let after = run.world.start(802, .agent)
        run.run()

        #expect(run.engine.session(between)?.chain.isComplete == false)
        #expect(run.engine.session(below, EngineRegistry.otherAgent)?.chain.sessions == [engineRoot(between)])
        #expect(run.engine.session(below, EngineRegistry.otherAgent)?.chain.isComplete == false)
        #expect(run.engine.session(after)?.chain == SessionChain.none)
        #expect(run.engine.memory.latestStartBeforeChange == between.startMicroseconds)
    }

    @Test func `the doubt does not depend on whether the agent's own entry changed`() {
        // The new file adds a path rule to the example agent's entry and leaves the other agent's as it was.
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        let other = world.start(701, .otherAgent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2, agentPath: true))
        engine.settle()
        world.tick()
        let freshAgent = world.start(800, .agent)
        let freshOther = world.start(801, .otherAgent)
        engine.run(world, from: &applied)

        #expect(engine.session(agent)?.chain.isComplete == false)
        #expect(engine.session(other, EngineRegistry.otherAgent)?.chain.isComplete == false)
        #expect(engine.session(freshAgent)?.chain == SessionChain.none)
        #expect(engine.session(freshOther, EngineRegistry.otherAgent)?.chain == SessionChain.none)
    }

    @Test(arguments: [false, true])
    func `a process reported in the moment under way is not compared with the change; one resolved before it is`(
        settledFirst: Bool
    ) {
        var world = EngineWorld()
        world.start(600, .shell)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        world.tick()
        let agent = world.start(700, .agent)
        for event in world.events[applied...] {
            engine.apply(event)
        }
        if settledFirst {
            // Its moment was resolved under the file used before.
            engine.settle()
        }
        engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        engine.settle()

        #expect(engine.session(agent)?.chain.isComplete == !settledFirst)
    }
}

@Suite("Session engine: a change of registry file during a run")
struct SessionEngineChangeDuringRunTests {
    @Test(arguments: [false, true])
    func `a change during the opening compares with nothing read, and one after it with what the opening read`(
        afterTheMarker: Bool
    ) {
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        var engine = Engine.fixture(opened: false)
        world.events.forEach { engine.apply($0) }
        if afterTheMarker {
            engine.apply(.resynchronized)
        }
        engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        if !afterTheMarker {
            engine.apply(.resynchronized)
        }
        engine.settle()

        #expect(engine.memory.latestStartBeforeChange == (afterTheMarker ? agent.startMicroseconds : Int64.min))
        #expect(engine.session(agent)?.chain.isComplete == !afterTheMarker)
    }

    @Test func `a change during a resync: an agent started inside the gap has a complete answer and a session in doubt`(
    ) throws {
        var run = ChangedFile(to: nil)
        let lastSeen = run.world.time
        run.world.tick(5)
        let fresh = run.world.start(800, .agent)
        try run.engine.apply(.gap(#require(ObservationGap(
            from: lastSeen, to: run.world.time, reason: .subscriberFellBehind
        ))))
        try run.engine.apply(.appeared(#require(run.world.records[run.shell])))
        try run.engine.apply(.appeared(#require(run.world.records[run.agent])))
        run.engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        try run.engine.apply(.appeared(#require(run.world.records[fresh])))
        run.engine.apply(.resynchronized)
        run.engine.settle()

        // Its walk started after everything read before the change, so its answer is complete; but it was first seen
        // at a resync, so it may have begun inside the gap, and its session says that.
        #expect(run.engine.answer(for: fresh)?.attribution.enclosing == SessionChain.none)
        let session = try #require(run.engine.session(fresh))
        #expect(session.gaps.count == 1)
        #expect(!session.chain.isComplete)
        #expect(run.engine.session(run.agent)?.chain.isComplete == false)
    }
}

@Suite("Session engine: a change of registry file, and processes that exited before it")
struct SessionEngineChangeAfterExitTests {
    /// An agent's tool and a tool of no session, both exited and still in the table.
    struct Exited {
        var run = ChangedFile(to: nil)
        let inSession: ProcessKey
        let inNone: ProcessKey

        init() {
            inSession = run.world.start(701, .curl, parent: run.agent)
            inNone = run.world.start(601, .curl, parent: run.shell)
            run.run()
            run.world.tick()
            run.world.exit(inSession)
            run.world.exit(inNone)
            run.run()
        }

        /// Both answers are kept, and both say that a session may have been missed: the one in a session for good, the
        /// one in none until it `isAsked` about, since the new file finds nothing the file before it missed.
        func expectDoubt(isAsked: Bool, sourceLocation: SourceLocation = #_sourceLocation) throws {
            let session = try #require(run.engine.answer(for: inSession), sourceLocation: sourceLocation)
            #expect(session.attribution.session == engineRoot(run.agent), sourceLocation: sourceLocation)
            #expect(session.attribution.enclosing?.isComplete == false, sourceLocation: sourceLocation)
            let none = try #require(run.engine.answer(for: inNone), sourceLocation: sourceLocation)
            #expect(none.attribution.session == nil, sourceLocation: sourceLocation)
            #expect(none.mayHaveLostSession == !isAsked, sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: [true, false])
    func `an answer kept for a process that exited says at a change that it may have missed a session, until asked`(
        fileChanged: Bool
    ) throws {
        var exited = Exited()
        let before = try #require(exited.run.engine.answer(for: exited.inSession)?.attribution)
        #expect(before.enclosing == SessionChain.none)
        #expect(exited.run.engine.answer(for: exited.inNone)?.mayHaveLostSession == false)
        exited.run.engine.replaceRecognizer(EngineRegistry.matcher(sequence: fileChanged ? 2 : 1))

        // At once, with nothing settled: no news of the process will come. The one in no session is asked about when
        // the moment is settled, and the new file finds nothing above it that the file before it missed.
        for isAsked in [false, true, true] {
            let after = try #require(exited.run.engine.answer(for: exited.inSession))
            #expect(after.attribution.enclosing?.isComplete == !fileChanged)
            #expect(after.attribution.enclosing?.sessions == [])
            #expect(after.attribution.session == engineRoot(exited.run.agent))
            #expect(after.attribution.link == before.link)
            #expect(!after.mayHaveLostSession)
            #expect(exited.run.engine.answer(for: exited.inNone)?.mayHaveLostSession == (fileChanged && !isAsked))
            #expect(exited.run.engine.answer(for: exited.inNone)?.attribution.enclosing == nil)
            exited.run.engine.settle()
        }
    }

    @Test func `so does one the table let go of, while the engine still has its answer`() throws {
        var exited = Exited()
        // A gap longer than an exited record is kept: the table lets go of it, and the engine forgets it when the
        // next moment begins.
        let from = exited.run.world.time
        exited.run.world.tick(120)
        let gap = try #require(ObservationGap(from: from, to: exited.run.world.time, reason: .sourceFailed))
        exited.run.engine.apply(.gap(gap))
        #expect(exited.run.engine.table.process(exited.inNone) == nil)
        exited.run.engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        #expect(exited.run.engine.answer(for: exited.inNone)?.mayHaveLostSession == true)
        #expect(exited.run.engine.answer(for: exited.inSession)?.attribution.enclosing?.isComplete == false)
    }

    /// Inside a run nothing is resolved until its marker, and the run restates only what is running.
    @Test(arguments: [false, true])
    func `so does one that exited before a resync or a second opening the change comes inside`(
        secondOpening: Bool
    ) throws {
        var exited = Exited()
        let lastSeen = exited.run.world.time
        exited.run.world.tick(5)
        if secondOpening {
            exited.run.engine.beginOpening(after: .sourceFailed)
        } else {
            try exited.run.engine.apply(.gap(#require(ObservationGap(
                from: lastSeen, to: exited.run.world.time, reason: .subscriberFellBehind
            ))))
        }
        try exited.run.engine.apply(.appeared(#require(exited.run.world.records[exited.run.shell])))
        #expect(exited.run.engine.isInRun)
        exited.run.engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        exited.run.engine.settle()
        try exited.expectDoubt(isAsked: false)

        try exited.run.engine.apply(.appeared(#require(exited.run.world.records[exited.run.agent])))
        exited.run.engine.apply(.resynchronized)
        // With exact times, a second opening is read at the new stream's first event after its marker.
        exited.run.world.tick()
        exited.run.world.chdir(exited.run.shell, "/Users/example/dev/storefront")
        try exited.run.engine.apply(#require(exited.run.world.events.last))
        exited.run.engine.settle()
        #expect(!exited.run.engine.isInRun)
        try exited.expectDoubt(isAsked: true)
    }

    @Test func `the seam gives the kept answer with the change's doubt`() {
        var driver = SeamDriver()
        let shell = driver.world.start(600, .shell)
        let tool = driver.world.start(601, .curl, parent: shell)
        driver.run()
        driver.world.tick()
        driver.world.exit(tool)
        driver.run()
        driver.seam.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        guard case let .answered(answer) = driver.seam.attribution(of: tool) else {
            Issue.record("A process that exited has no answer after a change of file.")
            return
        }
        #expect(answer.attribution.session == nil)
        #expect(answer.mayHaveLostSession)

        driver.run()
        guard case let .answered(asked) = driver.seam.attribution(of: tool) else {
            Issue.record("A process that exited has no answer once a change of file is settled.")
            return
        }
        #expect(asked.attribution == answer.attribution)
        #expect(!asked.mayHaveLostSession)
    }
}

@Suite("Session engine: what the end of a change's doubt leaves alone")
struct SessionEngineChangeOtherDoubtTests {
    @Test func `a session first seen at the end of a gap after a change still says its chain may be incomplete`(
    ) throws {
        var run = ChangedFile()
        let from = run.world.time
        run.world.tick(5)
        try run.engine.apply(.gap(#require(ObservationGap(from: from, to: run.world.time, reason: .sourceFailed))))
        let fresh = run.world.start(800, .agent)
        run.run()

        #expect(run.engine.answer(for: fresh)?.attribution.enclosing == SessionChain.none)
        #expect(run.engine.session(fresh)?.gaps.count == 1)
        #expect(run.engine.session(fresh)?.chain.isComplete == false)
    }

    @Test func `an agent below a process whose parent is not known still says its chain is not known`() {
        var run = ChangedFile()
        let unknown = run.world.start(800, .shell, unknownParent: true)
        let agent = run.world.start(801, .agent, parent: unknown)
        run.run()

        #expect(run.engine.session(agent)?.chain == SessionChain.notKnown)
        #expect(run.engine.answer(for: agent)?.attribution.walkEnd == .parentUnknown(.notReported))
    }

    @Test func `a memory that dropped a process keeps a chain built after the change in doubt`() {
        var limits = SessionEngineLimits()
        limits.memoryCapacity = 2
        var run = ChangedFile(limits: limits)
        for pid in Int32(810) ..< 813 {
            run.world.start(pid, .curl, parent: run.agent)
        }
        run.run()
        #expect(run.engine.memory.evictions > 0)
        run.world.tick()
        let fresh = run.world.start(800, .agent)
        run.run()

        #expect(run.engine.session(fresh)?.chain == SessionChain.notKnown)
    }

    @Test func `a session found in a second opening held while the file changed still says its chain may be incomplete`(
    ) throws {
        var run = ChangedFile(to: nil)
        run.engine.beginOpening(after: .notRunning)
        run.world.tick(30)
        let fresh = run.world.start(800, .agent)
        try [run.shell, run.agent, fresh].forEach { key in
            try run.engine.apply(.appeared(#require(run.world.records[key])))
        }
        run.engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        run.engine.apply(.resynchronized)
        // With exact times, the opening is read at the new stream's first event after its marker.
        run.world.tick()
        run.world.chdir(run.shell, "/Users/example/dev/storefront")
        try run.engine.apply(#require(run.world.events.last))
        run.engine.settle()

        #expect(!run.engine.isInRun)
        #expect(run.engine.answer(for: fresh)?.attribution.enclosing == SessionChain.none)
        #expect(run.engine.session(fresh)?.gaps.count == 1)
        #expect(run.engine.session(fresh)?.chain.isComplete == false)
    }
}
