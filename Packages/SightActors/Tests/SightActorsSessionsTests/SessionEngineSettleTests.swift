// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// The contract of `settle()`: it is called only when no event of the latest moment can still come, and an event
// applied at or before the moment it last settled through is counted. `replaceRecognizer` settles nothing, so it may be
// called at any time (actors-and-agents §4, "Order").

@Suite("Session engine: when a moment may be settled")
struct SessionEngineSettleTests {
    /// An agent that exits at the moment its own agent child appears, with the two events of that moment still to come.
    struct Launcher {
        var world: EngineWorld
        var engine: Engine
        let launcher: ProcessKey
        let child: ProcessKey
        let exit: ProcessEvent
        let appeared: ProcessEvent

        init() {
            var world = EngineWorld()
            var engine = Engine.fixture()
            launcher = world.start(700, .agent)
            var applied = 0
            engine.run(world, from: &applied)
            world.tick()
            world.exit(launcher)
            child = world.start(701, .agent, parent: launcher)
            exit = world.events[applied]
            appeared = world.events[applied + 1]
            self.world = world
            self.engine = engine
        }
    }

    /// A 33-deep chain of shells under an agent, and an agent run by the last one, all at one moment.
    struct DeepChain {
        let agent: ProcessKey
        let leaf: ProcessKey
        /// The events before the moment.
        let before: [ProcessEvent]
        /// The events of the moment, deepest first as a provider with exact times may send them, each process's own in
        /// order.
        let moment: [ProcessEvent]

        init() {
            var world = EngineWorld()
            agent = world.start(700, .agent)
            let applied = world.events.count
            world.tick()
            var parent = agent
            for depth in 1 ... 33 {
                parent = world.start(Int32(1000 + depth), .shell, parent: parent)
            }
            let last = world.start(2000, .shell, parent: parent)
            world.exec(last, .agent)
            leaf = last
            before = Array(world.events[..<applied])
            let all = Array(world.events[applied...])
            moment = Array(all.suffix(2)) + all.dropLast(2).reversed()
        }

        /// An engine that has applied the events before the moment, and settled.
        func engine() -> Engine {
            var engine = Engine.fixture()
            before.forEach { engine.apply($0) }
            engine.settle()
            return engine
        }
    }

    @Test func `a launcher that exits as its agent child appears is one session, when the moment is settled once`() {
        var fixture = Launcher()
        fixture.engine.apply(fixture.exit)
        fixture.engine.apply(fixture.appeared)
        fixture.engine.settle()

        let engine = fixture.engine
        #expect(engine.sessions.count == 1)
        #expect(engine.session(fixture.launcher)?.life == .running(heldOpenBy: .otherProcessesOfTheAgent))
        #expect(engine.answer(for: fixture.child)?.attribution.session == engineRoot(fixture.launcher))
        #expect(engine.eventsAfterSettle == 0)
    }

    @Test func `an event after a settle inside its moment is counted, and is applied all the same`() {
        var fixture = Launcher()
        fixture.engine.apply(fixture.exit)
        fixture.engine.settle()
        #expect(fixture.engine.eventsAfterSettle == 0)
        fixture.engine.apply(fixture.appeared)
        fixture.engine.settle()

        #expect(fixture.engine.eventsAfterSettle == 1)
        #expect(fixture.engine.answer(for: fixture.child) != nil)
    }

    @Test func `an event at an earlier moment than one settled is counted too`() {
        var fixture = Launcher()
        fixture.engine.apply(fixture.exit)
        fixture.engine.settle()
        fixture.world.tick(-1)
        let early = fixture.world.start(702, .curl)
        fixture.engine.apply(fixture.world.events[fixture.world.events.count - 1])
        fixture.engine.settle()

        #expect(fixture.engine.eventsAfterSettle == 1)
        #expect(fixture.engine.answer(for: early) != nil)
    }

    @Test func `settling between moments, as the engine does itself, is never counted`() {
        var fixture = Launcher()
        fixture.engine.apply(fixture.exit)
        fixture.engine.apply(fixture.appeared)
        fixture.engine.settle()
        fixture.world.tick()
        fixture.world.start(702, .curl, parent: fixture.child)
        fixture.engine.apply(fixture.world.events[fixture.world.events.count - 1])
        fixture.world.tick()
        fixture.world.start(703, .curl, parent: fixture.child)
        fixture.engine.apply(fixture.world.events[fixture.world.events.count - 1])
        fixture.engine.settle()

        #expect(fixture.engine.eventsAfterSettle == 0)
    }

    @Test func `a chain of 33 at one moment is one session, and a settle after each event is counted`() {
        let chain = DeepChain()
        var once = chain.engine()
        chain.moment.forEach { once.apply($0) }
        once.settle()
        var each = chain.engine()
        for event in chain.moment {
            each.apply(event)
            each.settle()
        }

        #expect(once.sessions.count == 1)
        #expect(once.answer(for: chain.leaf)?.attribution.session == engineRoot(chain.agent))
        #expect(once.eventsAfterSettle == 0)
        #expect(each.eventsAfterSettle == chain.moment.count - 1)
    }

    @Test(arguments: [1, 18, 34])
    func `a chain of 33 at one moment gives the same sessions whether or not the recognizer is replaced part-way`(
        after count: Int
    ) {
        let chain = DeepChain()
        var plain = chain.engine()
        chain.moment.forEach { plain.apply($0) }
        plain.settle()

        // The file it is given again changes nothing.
        var again = chain.engine()
        chain.moment.prefix(count).forEach { again.apply($0) }
        again.replaceRecognizer(EngineRegistry.matcher())
        chain.moment.dropFirst(count).forEach { again.apply($0) }
        again.settle()
        #expect(again.sessions == plain.sessions)
        #expect(again.eventsAfterSettle == 0)

        // A new file gives the same sessions wherever in the moment it came, and the same as one read before it.
        var changed = chain.engine()
        chain.moment.prefix(count).forEach { changed.apply($0) }
        changed.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        chain.moment.dropFirst(count).forEach { changed.apply($0) }
        changed.settle()
        var before = chain.engine()
        before.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        chain.moment.forEach { before.apply($0) }
        before.settle()
        #expect(changed.sessions.count == 1)
        #expect(changed.sessions == before.sessions)
        #expect(changed.answer(for: chain.leaf)?.attribution.session == engineRoot(chain.agent))
        #expect(changed.eventsAfterSettle == 0)
    }

    @Test(arguments: [1, 2])
    func `replacing the recognizer in the middle of a moment does not close the moment`(sequence: Int) {
        var fixture = Launcher()
        fixture.engine.apply(fixture.exit)
        fixture.engine.replaceRecognizer(EngineRegistry.matcher(sequence: sequence))
        // Nothing was resolved: the exit is still waiting for the end of its moment.
        #expect(fixture.engine.session(fixture.launcher)?.life == .running(heldOpenBy: .root))

        fixture.engine.apply(fixture.appeared)
        fixture.engine.settle()

        let engine = fixture.engine
        #expect(engine.sessions.count == 1)
        #expect(engine.session(fixture.launcher)?.life == .running(heldOpenBy: .otherProcessesOfTheAgent))
        #expect(engine.answer(for: fixture.child)?.attribution.session == engineRoot(fixture.launcher))
        #expect(engine.eventsAfterSettle == 0)
    }

    @Test func `where a new file comes in a moment changes nothing about what the moment's events are`() throws {
        // At one moment another process starts, and a shell runs the agent in its place: a start, seen as it came,
        // whichever side of the new file it falls on.
        struct Settled {
            var engine: Engine
            var shell: ProcessKey
            var moment: Date
        }
        func settled(fileFirst: Bool) -> Settled {
            var world = EngineWorld()
            let shell = world.start(700, .shell)
            var engine = Engine.fixture()
            var applied = 0
            engine.run(world, from: &applied)
            world.tick()
            world.start(701, .curl)
            world.exec(shell, .agent)
            engine.apply(world.events[applied])
            if fileFirst {
                engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
            }
            engine.apply(world.events[applied + 1])
            if !fileFirst {
                engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
            }
            engine.settle()
            return Settled(engine: engine, shell: shell, moment: world.time)
        }
        let first = settled(fileFirst: true)
        let second = settled(fileFirst: false)

        #expect(first.engine.sessions == second.engine.sessions)
        let session = try #require(first.engine.session(first.shell))
        #expect(session.firstSeenIsStart)
        #expect(session.activity.latest(.process) == .known(first.moment))
        #expect(first.engine.eventsAfterSettle == 0 && second.engine.eventsAfterSettle == 0)
    }

    @Test func `a new file marks the memory at once, and what it restates is resolved when the moment ends`() {
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        let child = world.start(701, .curl, parent: agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        #expect(engine.answer(for: child)?.attribution.enclosing?.isComplete == true)

        engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        #expect(engine.memory.registryChanges == 1)
        #expect(engine.memory.chain(of: engineRoot(agent))?.isComplete == false)
        #expect(engine.answer(for: child)?.attribution.enclosing?.isComplete == true)

        engine.settle()
        #expect(engine.answer(for: child)?.attribution.session == engineRoot(agent))
        #expect(engine.answer(for: child)?.attribution.enclosing?.isComplete == false)
        #expect(engine.eventsAfterSettle == 0)
    }

    @Test func `a resync that reports a record last seen before the moment settled is not counted`() throws {
        // The second check's survivor N6: a resync may report a process's old record, which is allowed.
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        world.tick()
        world.start(701, .curl)
        engine.run(world, from: &applied)
        // The subscriber falls behind; the resync reports the agent with the record it last had, seen at the start.
        let from = world.time
        world.tick(5)
        try engine.apply(.gap(#require(ObservationGap(from: from, to: world.time, reason: .subscriberFellBehind))))
        try engine.apply(.appeared(#require(world.records[agent])))
        engine.apply(.resynchronized)
        engine.settle()

        #expect(engine.eventsAfterSettle == 0)
        #expect(engine.session(agent)?.life == .running(heldOpenBy: .root))
    }
}
