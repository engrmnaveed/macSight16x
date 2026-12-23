// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// A session can be recognized once its root has exited, or runs something else. Then the program comes from what the
// table still has of the root, or is not known (actors-and-agents §4, "The root's program").

@Suite("Session engine: the program of a session that was recognized late")
struct SessionRootProgramLateTests {
    @Test(arguments: SessionEngineEndedTests.FileComes.allCases)
    func `a session whose root was gone when it was recognized has the program of the root's last record`(
        file comes: SessionEngineEndedTests.FileComes
    ) {
        let fixture = SessionEngineEndedTests.NeverKept(file: comes)
        let expected = EngineProgram.otherAgent.ofASession

        #expect(fixture.engine.answer(for: fixture.server)?.rootProgram == expected)
        #expect(fixture.engine.answer(for: fixture.again)?.rootProgram == expected)
        #expect(fixture.engine.sessions[engineRoot(fixture.again, EngineRegistry.otherAgent)]?.rootProgram == expected)
    }

    @Test func `a session never kept is not known by its program once the root's record is gone`() {
        // The new file names the program's session after its exit; then the table lets the program's record go.
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var run = FirstFile(limits: limits)
        let program = run.world.start(700, .otherAgent)
        let server = run.world.start(701, .tmux, parent: program)
        let other = run.world.start(702, .curl)
        run.run()
        run.world.exit(program)
        run.run()
        run.change()
        let root = engineRoot(program, EngineRegistry.otherAgent)
        #expect(run.engine.answer(for: server)?.attribution.session == root)
        #expect(run.engine.sessions.isEmpty)
        #expect(run.program(server) == .some(EngineProgram.otherAgent.ofASession))

        run.world.exit(other)
        run.run()
        #expect(run.engine.table.process(program) == nil)
        let late = run.world.start(703, .curl, parent: server)
        run.run()

        #expect(run.engine.answer(for: late)?.attribution.session == root)
        #expect(run.program(late) == .some(.notKnown))
        // An answer that had it keeps it, also when it is worked out again.
        run.change(to: EngineRegistry.matcher(sequence: 3))
        #expect(run.engine.answer(for: server)?.attribution.session == root)
        #expect(run.program(server) == .some(EngineProgram.otherAgent.ofASession))
        #expect(run.program(late) == .some(.notKnown))
    }

    /// What a root ran when a walk found its session, and by which kind of rule; what it runs in its place when its own
    /// answer first names the session; and the program the session has then.
    struct FoundLate {
        var found = EngineProgram.agent
        var rule = MatchRule.codeSignature
        var then: EngineProgram?
        var expected = SessionRootProgram.notKnown
    }

    static let foundLate = [
        FoundLate(expected: EngineProgram.agent.ofASession),
        FoundLate(then: .tmux),
        FoundLate(then: .shell),
        // The agent by its path, then the agent by its signature: the session was found by its path, so the program its
        // root runs now is not the one it was recognized by.
        FoundLate(found: SessionDroppedProgramTests.unsignedThere, rule: .executablePath, then: .agentElsewhere),
    ]

    /// An agent whose session only the walk of another process has found. It joined an outer one's session. The memory,
    /// too small for all of them, then dropped that, and the walk of an agent below it found another agent above it by
    /// then, so took it for the root of a session of its own. No answer names that session until the agent is resolved
    /// again.
    struct OnlyAWalkFoundIt {
        var run: FirstFile
        let agent: ProcessKey

        init(outer: EngineProgram, _ found: EngineProgram, file: AgentMatcher, keepingEnded: Int = 256) {
            var limits = SessionEngineLimits()
            limits.memoryCapacity = 4
            limits.endedSessionLimit = keepingEnded
            run = FirstFile(file, limits: limits)
            let outer = run.world.start(700, outer)
            let middle = run.world.start(701, .node, parent: outer)
            agent = run.world.start(702, found, parent: middle)
            run.run()
            run.exec(middle, [.bot])
            for pid in Int32(800) ..< 804 {
                run.world.start(pid, .otherAgent)
                run.run()
            }
            #expect(run.engine.memory.evictions > 0)
            run.world.start(703, .otherAgent, parent: agent)
            run.run()
            #expect(run.engine.sessions.keys.allSatisfy { $0.process != agent })
            #expect(run.engine.answer(for: agent)?.attribution.session?.process == outer)
        }
    }

    @Test(arguments: foundLate)
    func `a session first named by its root's own answer after the root ran something else has no program`(
        row: FoundLate
    ) throws {
        var fixture = OnlyAWalkFoundIt(outer: .agent, row.found, file: EngineRegistry.matcher(agentPath: true))
        if let program = row.then {
            fixture.run.exec(fixture.agent, [program])
        } else {
            fixture.run.world.start(704, .curl, parent: fixture.agent)
            fixture.run.run()
        }

        let session = try #require(fixture.run.engine.session(fixture.agent, rule: row.rule))
        #expect(session.rootProgram == row.expected)
    }

    @Test func `a session kept with no program has none once it is dropped, whatever its root ran since`() {
        // Its root was found running a tool. It then runs the agent's second program, the only one a newer file knows.
        let file = ToldFixture.matcher(.both)
        var fixture = OnlyAWalkFoundIt(outer: .helper, .helper, file: file, keepingEnded: 0)
        let root = engineRoot(fixture.agent, ToldFixture.listed)
        fixture.run.exec(fixture.agent, [.tmux])
        let member = fixture.run.world.start(704, .curl, parent: fixture.agent)
        fixture.run.run()
        #expect(fixture.run.engine.sessions[root]?.rootProgram == .notKnown)
        fixture.run.exec(fixture.agent, [.search])
        for key in [fixture.agent, member] {
            fixture.run.world.exit(key)
            fixture.run.run()
        }
        #expect(fixture.run.engine.sessions[root] == nil)
        fixture.run.change(to: ToldFixture.matcher(.theSecond, sequence: 2))
        let late = fixture.run.world.start(705, .curl, parent: member)
        fixture.run.run()

        #expect(fixture.run.engine.answer(for: late)?.attribution.session == root)
        #expect(fixture.run.program(late) == .some(.notKnown))
    }

    @Test func `a session found by a member when its root ran something else never gives that program`() throws {
        // This stream breaks its contract: it reports the root again after its exit, once the session was dropped and
        // the table had let the root's record go. Then a late process names the session.
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        limits.endedSessionLimit = 0
        var family = SessionRootProgramTests.Family(limits: limits)
        family.exit(family.tool, family.agent, family.server)
        #expect(family.run.engine.sessions.isEmpty && family.run.engine.table.process(family.agent) == nil)
        let start = family.agent.startMicroseconds - EngineWorld.boot
        family.run.world.start(family.agent.pid, .shell, startedAt: start)
        let late = family.run.world.start(703, .curl, parent: family.server)
        family.run.run()

        let session = try #require(family.run.engine.session(family.agent), "It is kept again, found by the late one.")
        #expect(session.rootProgram == .notKnown)
        #expect(family.run.program(late) == .some(.notKnown))
        #expect(family.run.program(family.agent) == .some(nil))
        // Nothing the root does later makes it known.
        family.run.exec(family.agent, [.agent])
        #expect(family.run.program(late) == .some(.notKnown))
    }
}
