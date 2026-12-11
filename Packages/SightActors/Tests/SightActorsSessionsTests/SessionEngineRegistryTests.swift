// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// A change of registry file keeps the memory (actors-and-agents §4, "End" and "The memory"): a process remembered in a
// session keeps it, unless the new file recognizes it as another agent, or as its ended session's agent; every running
// process is resolved again by the new file; every chain says it may be incomplete.

@Suite("Session engine: a change of registry file")
struct SessionEngineRegistryTests {
    @Test func `a session the new file does not recognize keeps its processes while its root runs`() throws {
        // The review's smallest case: a shell, an agent the new file does not know, and a tool below it.
        var world = EngineWorld()
        let shell = world.start(600, .shell)
        let root = world.start(700, .otherAgent, parent: shell)
        let tool = world.start(701, .curl, parent: root)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2, other: false))
        engine.settle()

        let session = engineRoot(root, EngineRegistry.otherAgent)
        #expect(engine.answer(for: root)?.attribution.session == session)
        #expect(engine.answer(for: tool)?.attribution.session == session)
        #expect(engine.answer(for: tool)?.mayHaveLostSession == false)
        let kept = try #require(engine.sessions[session])
        #expect(kept.life == .running(heldOpenBy: .root))
        #expect(kept.counts.membersRunning == 1)
        #expect(!kept.chain.isComplete)
        #expect(!kept.boundsAreKnown)

        // An agent started afterwards from the same shell: the file used before may have missed a session above it.
        world.tick()
        let later = world.start(702, .agent, parent: shell)
        engine.run(world, from: &applied)
        #expect(engine.session(later)?.chain == SessionChain(sessions: [], leftOut: 0, isComplete: false))
    }

    @Test func `a process the new file calls another agent's root is a session inside its own; its tools stay outside`(
    ) throws {
        // The cost of keeping the memory: the tool was remembered in the outer session before the change and stays a
        // member of it until it exits, while a tool started afterwards joins the newly recognized agent's session.
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        let inner = world.start(701, .otherAgent, parent: agent)
        let tool = world.start(702, .curl, parent: inner)
        var engine = Engine.fixture(registry: EngineRegistry.matcher(other: false))
        var applied = 0
        engine.run(world, from: &applied)
        #expect(engine.answer(for: inner)?.attribution.session == engineRoot(agent))

        engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        world.tick()
        let later = world.start(703, .curl, parent: inner)
        engine.run(world, from: &applied)

        let nested = engineRoot(inner, EngineRegistry.otherAgent)
        let session = try #require(engine.sessions[nested])
        #expect(session.chain.sessions == [engineRoot(agent)])
        #expect(!session.chain.isComplete)
        #expect(engine.answer(for: tool)?.attribution.session == engineRoot(agent))
        #expect(engine.answer(for: later)?.attribution.session == nested)
        #expect(engine.session(agent)?.counts.membersRunning == 1)
    }

    @Test func `a member of an ended session that the new file recognizes as its agent is a session of its own`(
    ) throws {
        // The review's smallest case: a file at the agent's path, unrecognized until a refresh adds that path rule.
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        let copy = EngineProgram(path: EngineProgram.agent.path, signing: EngineProgram.pathAgent.signing)
        let member = world.start(701, copy, parent: agent)
        world.tick()
        world.exit(agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        #expect(engine.session(agent)?.life == .ended(stillRunning: 1))

        engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2, agentPath: true))
        engine.settle()

        let own = try #require(engine.session(member, rule: .executablePath))
        #expect(own.chain.sessions == [engineRoot(agent)])
        #expect(own.replaced == engineRoot(agent))
        let ended = try #require(engine.session(agent))
        #expect(ended.life == .ended(stillRunning: 0))
        #expect(ended.counts.agentMembersRunning == 0)
    }

    @Test(arguments: [false, true])
    func `a file that comes after a settle waits for the next moment, unless the owner settles again`(
        settlesAgain: Bool
    ) {
        // A program the old file does not know runs, and exits at the next moment. The new file knows it as an agent.
        var world = EngineWorld()
        let other = world.start(700, .otherAgent)
        var engine = Engine.fixture(registry: EngineRegistry.matcher(other: false))
        var applied = 0
        engine.run(world, from: &applied)
        engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        if settlesAgain {
            // The stream is quiet: the owner resolves the change at once, as of the latest moment.
            engine.settle()
        }
        world.tick()
        world.exit(other)
        engine.run(world, from: &applied)

        // Waiting, the process is resolved with its exit, as when the file comes inside that moment: a session that
        // began and ended unseen is never claimed. Resolved at once, it was running the agent.
        #expect((engine.session(other, EngineRegistry.otherAgent) != nil) == settlesAgain)
        #expect(engine.eventsAfterSettle == 0)
    }

    @Test func `at a change every session kept says it may be incomplete, one that no answer names again too`() {
        var world = EngineWorld()
        // An agent that ends with nothing left running, and one whose root runs another agent in its place, which
        // leaves its first session with no member: no process resolved again names either.
        let ended = world.start(700, .agent)
        let moved = world.start(800, .agent)
        world.tick()
        world.exit(ended)
        world.exec(moved, .otherAgent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        #expect(engine.session(ended)?.life == .ended(stillRunning: 0))
        #expect(engine.session(moved)?.rootNowIn == engineRoot(moved, EngineRegistry.otherAgent))
        #expect(engine.session(moved)?.counts.membersRunning == 0)
        #expect(engine.session(ended)?.chain.isComplete == true)
        #expect(engine.session(moved)?.chain.isComplete == true)

        engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        engine.settle()

        #expect(engine.session(ended)?.chain.isComplete == false)
        #expect(engine.session(moved)?.chain.isComplete == false)
        #expect(engine.session(ended)?.boundsAreKnown == false)
        #expect(engine.session(moved)?.boundsAreKnown == false)
    }

    /// The engine after `memberNoLongerTheAgent`, the agent, and the moment after its exit.
    struct NoLongerTheAgent {
        var engine: Engine
        let root: ProcessKey
        let nextMoment: Date
    }

    /// An agent's member, a file at the agent's path that the old file knows by a path rule, holds the session open
    /// after the agent exits; that moment is settled. A new file without the path rule comes, before the next moment
    /// or at its end; at that moment another process starts.
    static func memberNoLongerTheAgent(fileBeforeTheMoment: Bool) -> NoLongerTheAgent {
        var world = EngineWorld()
        let root = world.start(700, .agent)
        let copy = EngineProgram(path: EngineProgram.agent.path, signing: EngineProgram.pathAgent.signing)
        world.start(701, copy, parent: root)
        var engine = Engine.fixture(registry: EngineRegistry.matcher(agentPath: true))
        var applied = 0
        engine.run(world, from: &applied)
        world.tick()
        world.exit(root)
        engine.run(world, from: &applied)
        let file = EngineRegistry.matcher(sequence: 2)
        if fileBeforeTheMoment {
            engine.replaceRecognizer(file)
        }
        world.tick(5)
        world.start(702, .curl)
        for event in world.events[applied...] {
            engine.apply(event)
        }
        if !fileBeforeTheMoment {
            engine.replaceRecognizer(file)
        }
        engine.settle()
        return NoLongerTheAgent(engine: engine, root: root, nextMoment: world.time)
    }

    @Test(arguments: [true, false])
    func `what a waiting change resolves again is stamped with the moment it is resolved at`(
        fileBeforeTheMoment: Bool
    ) throws {
        let run = Self.memberNoLongerTheAgent(fileBeforeTheMoment: fileBeforeTheMoment)
        let session = try #require(run.engine.session(run.root))

        // The member stopped counting as the agent when the change was resolved, at the moment after the root's exit:
        // that is when the session ended, not when the root exited. A change resolved again is not seen live.
        #expect(session.life == .ended(stillRunning: 1))
        #expect(session.end == AgentSession.End(lastSeen: run.nextMoment, foundGone: run.nextMoment, isExact: false))
        #expect(run.engine.eventsAfterSettle == 0)
    }

    /// An agent's shell exits and that moment is settled. A gap in observation follows, longer than the table keeps an
    /// exit: the gap settles before the table lets the shell go. A late child of the shell is reported at the next
    /// moment. The new file comes right after the gap, before that moment, or once that moment was settled.
    static func lateChildAfterGap(fileAfterGap: Bool) -> (engine: Engine, late: ProcessKey) {
        var world = EngineWorld()
        var limits = SessionEngineLimits()
        limits.keptAfterExit = .seconds(2)
        let root = world.start(700, .agent)
        let shell = world.start(701, .shell, parent: root)
        var engine = Engine.fixture(limits: limits)
        var applied = 0
        engine.run(world, from: &applied)
        world.tick()
        world.exit(shell)
        engine.run(world, from: &applied)
        let from = world.time
        world.tick(5)
        engine.apply(.gap(ObservationGap(from: from, to: world.time, reason: .sourceFailed)!))
        let file = EngineRegistry.matcher(sequence: 2)
        if fileAfterGap {
            engine.replaceRecognizer(file)
        }
        world.tick()
        let late = world.start(702, .curl, parent: shell)
        engine.run(world, from: &applied)
        if !fileAfterGap {
            engine.replaceRecognizer(file)
            engine.settle()
        }
        return (engine, late)
    }

    @Test func `a file that comes right after a gap forgets what the gap let go of, as one that comes later`() throws {
        let afterGap = Self.lateChildAfterGap(fileAfterGap: true)
        let later = Self.lateChildAfterGap(fileAfterGap: false)

        #expect(afterGap.engine.sessions == later.engine.sessions)
        #expect(afterGap.engine.tracked.mapValues(\.answer) == later.engine.tracked.mapValues(\.answer))
        #expect(afterGap.engine.memory.entries == later.engine.memory.entries)
        // The shell was let go for its time, so the late child finds no session, and may have lost one.
        let answer = try #require(afterGap.engine.answer(for: afterGap.late))
        #expect(answer.attribution.session == nil)
        #expect(answer.attribution.walkEnd == .parentGone)
        #expect(answer.mayHaveLostSession)
        #expect(afterGap.engine.eventsAfterSettle == 0)
    }

    /// The review's smallest stream: a shell and its agent child, which is the root of its own session; at the next
    /// moment a new file comes, another process starts and the shell runs the agent in its place. Where the file comes:
    /// after the moment before was settled, between the moment's two events, or at its end, before it is settled.
    enum FileComes: CaseIterable {
        case beforeTheMoment, insideTheMoment, atTheMomentsEnd
    }

    struct ShellAndChild {
        var engine: Engine
        let shell: ProcessKey
        let child: ProcessKey
    }

    static func shellAndChild(file comes: FileComes) -> ShellAndChild {
        var world = EngineWorld()
        let shell = world.start(100, .shell)
        let child = world.start(101, .agent, parent: shell)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        world.tick()
        world.start(102, .curl)
        world.exec(shell, .agent)
        let file = EngineRegistry.matcher(sequence: 2)
        for (index, event) in world.events[applied...].enumerated() {
            if comes == .beforeTheMoment && index == 0 || comes == .insideTheMoment && index == 1 {
                engine.replaceRecognizer(file)
            }
            engine.apply(event)
        }
        if comes == .atTheMomentsEnd {
            engine.replaceRecognizer(file)
        }
        engine.settle()
        return ShellAndChild(engine: engine, shell: shell, child: child)
    }

    @Test func `a new file gives the same sessions wherever it comes, and the child stays in its own session`() throws {
        let runs = FileComes.allCases.map { Self.shellAndChild(file: $0) }
        let first = try #require(runs.first)

        for run in runs {
            #expect(run.engine.sessions == first.engine.sessions)
            #expect(run.engine.eventsAfterSettle == 0)
        }
        #expect(first.engine.answer(for: first.child)?.attribution.session == engineRoot(first.child))
        let child = try #require(first.engine.session(first.child))
        #expect(child.life == .running(heldOpenBy: .root))
        #expect(first.engine.session(first.shell)?.firstSeenIsStart == true)
        #expect(first.engine.sessions.count == 2)
    }
}
