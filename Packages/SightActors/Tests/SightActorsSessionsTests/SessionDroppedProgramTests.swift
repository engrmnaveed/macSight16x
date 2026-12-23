// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// A session the engine no longer keeps can still be named by a process reported late. The answer gives the program the
// session had, whatever its root ran since and whatever the file in use now says of either. Only of a session it never
// kept does the engine have nothing but the root's last record (actors-and-agents §4, "The root's program").

@Suite("Session engine: the program of a session it does not keep")
struct SessionDroppedProgramTests {
    static let listed = ToldFixture.listed

    /// Every ended session is dropped at once.
    static func keepingNone(exited: Int = SessionEngineLimits().exitedLimit) -> SessionEngineLimits {
        var limits = SessionEngineLimits()
        limits.endedSessionLimit = 0
        limits.exitedLimit = exited
        return limits
    }

    /// A session whose root ran one program after another, with a server it left behind, exited too; it is dropped.
    struct Dropped {
        var run: FirstFile
        let root: ProcessKey
        let server: ProcessKey

        init(_ programs: [EngineProgram], file: AgentMatcher, limits: SessionEngineLimits = keepingNone()) {
            run = FirstFile(file, limits: limits)
            root = run.world.start(700, programs[0])
            server = run.world.start(701, .tmux, parent: root)
            run.run()
            run.exec(root, Array(programs.dropFirst()))
            for key in [root, server] {
                run.world.exit(key)
                run.run()
            }
        }

        /// The program in the answer for a process that is reported only now, under the server.
        mutating func late() -> SessionRootProgram?? {
            let late = run.world.start(703, .curl, parent: server)
            run.run()
            return run.program(late)
        }
    }

    // MARK: - A session that was kept

    @Test func `with every limit at its default, a late answer gives the program the session had`() {
        // An agent of its own under the server keeps the server's record, and by it the root's, in the table. Once more
        // later sessions have ended than are kept, the person calls the root's first program just an app.
        var world = EngineWorld()
        var engine = ToldEngine.fixture(ToldRecognizer(ToldFixture.matcherOfTwo(), answers: [:]))
        var applied = 0
        func run() {
            engine.run(world, from: &applied)
            world.tick()
        }
        let root = world.start(700, .helper)
        let server = world.start(701, .tmux, parent: root)
        world.start(702, .otherAgent, parent: server)
        run()
        world.exec(root, .search)
        run()
        let later = (0 ... SessionEngineLimits().endedSessionLimit).map { world.start(Int32(1000 + $0), .agent) }
        run()
        for key in [root, server] + later {
            world.exit(key)
            run()
        }
        let named = engineRoot(root, Self.listed)
        #expect(engine.sessions[named] == nil && engine.table.process(root) != nil)

        engine.replaceRecognizer(ToldRecognizer(ToldFixture.matcherOfTwo(), answers: [ToldFixture.helper: .app]))
        engine.settle()
        let late = world.start(703, .curl, parent: server)
        run()

        #expect(engine.answer(for: late)?.attribution.session == named)
        #expect(engine.answer(for: late)?.rootProgram == EngineProgram.helper.ofASession)
        #expect(engine.answer(for: server)?.rootProgram == EngineProgram.helper.ofASession)
    }

    @Test func `a new file that knows the agent by its second program only leaves a late answer the first`() {
        var dropped = Dropped([.helper, .search], file: ToldFixture.matcherOfTwo())
        dropped.run.change(to: ToldFixture.matcher(.theSecond, sequence: 2))

        #expect(dropped.late() == .some(EngineProgram.helper.ofASession))
        let named = engineRoot(dropped.root, Self.listed)
        #expect(dropped.run.programs(naming: named) == [EngineProgram.helper.ofASession])
    }

    /// Another file at the agent's path, signed by nobody.
    static let unsignedThere = EngineProgram(path: EngineProgram.agent.path, signing: EngineProgram.pathAgent.signing)

    @Test func `with no change of file, another file at the path of an agent's rule leaves a late answer the first`() {
        // By its signature, read late, the first is another team's: the rule by path no longer fits it.
        let programs = [EngineProgram.atTheAgentsPath.unread, .atTheAgentsPath, Self.unsignedThere]
        var dropped = Dropped(programs, file: EngineRegistry.matcher(agentPath: true))

        #expect(dropped.late() == .some(EngineProgram.atTheAgentsPath.ofASession))
        let root = engineRoot(dropped.root, rule: .executablePath)
        #expect(dropped.run.programs(naming: root) == [EngineProgram.atTheAgentsPath.ofASession])
    }

    @Test func `a path that was not known when the session began is not added after it either`() {
        let pathless = EngineProgram(path: .unknown(.notReported), signing: EngineProgram.agent.signing)
        var dropped = Dropped([pathless, .agent], file: EngineRegistry.matcher())

        #expect(dropped.late() == .some(pathless.ofASession))
        #expect(dropped.run.programs(naming: engineRoot(dropped.root)) == [pathless.ofASession])
    }

    @Test func `each of the dropped sessions of one root has a program of its own`() {
        // One agent by its path, another agent, and the first again, by its signature: three sessions.
        var run = FirstFile(EngineRegistry.matcher(agentPath: true), limits: Self.keepingNone())
        let root = run.world.start(700, .shell)
        run.run()
        let ran: [(program: EngineProgram, session: SessionRoot)] = [
            (Self.unsignedThere, engineRoot(root, rule: .executablePath)),
            (.otherAgent, engineRoot(root, EngineRegistry.otherAgent)),
            (.agentElsewhere, engineRoot(root)),
        ]
        var servers: [ProcessKey] = []
        for (index, one) in ran.enumerated() {
            run.exec(root, [one.program])
            servers.append(run.world.start(Int32(701 + index), .tmux, parent: root))
            run.run()
        }
        for key in [root] + servers {
            run.world.exit(key)
            run.run()
        }
        #expect(run.engine.sessions.isEmpty && run.engine.endedSessionsDropped == ran.count)

        for (index, one) in ran.enumerated() {
            let late = run.world.start(Int32(711 + index), .curl, parent: servers[index])
            run.run()
            #expect(run.engine.answer(for: late)?.attribution.session == one.session)
            #expect(run.program(late) == .some(one.program.ofASession))
        }
    }

    @Test func `what is kept of a dropped session goes with its root's record`() {
        // Room for four exited records: of the sessions dropped, no more is kept than of roots the table still holds.
        var run = FirstFile.whole(limits: Self.keepingNone(exited: 4))
        var roots: [ProcessKey] = []
        for pid in Int32(700) ..< 720 {
            let root = run.world.start(pid, .agent)
            run.run()
            run.world.exit(root)
            run.run()
            roots.append(root)
        }
        #expect(run.engine.sessions.isEmpty && run.engine.endedSessionsDropped == 20)
        #expect(Set(run.engine.droppedPrograms.keys) == Set(roots.suffix(4)))

        let late = run.world.start(730, .curl, parent: roots[18])
        run.run()
        #expect(run.program(late) == .some(EngineProgram.agent.ofASession))
    }

    @Test func `once the root's record is gone too, a late answer says that the program is not known`() {
        var dropped = Dropped([.agent], file: EngineRegistry.matcher(), limits: Self.keepingNone(exited: 1))
        #expect(dropped.run.engine.table.process(dropped.root) == nil)

        #expect(dropped.late() == .some(.notKnown))
        #expect(dropped.run.program(dropped.server) == .some(EngineProgram.agent.ofASession))
    }

    // MARK: - A session that was never kept

    /// What a root ran, one after the other, before a file that knows its agent came, and the session's program.
    static let neverKept: [(programs: [EngineProgram], expected: SessionRootProgram)] = [
        ([.search], EngineProgram.search.ofASession),
        ([.tmux, .search], EngineProgram.search.ofASession),
        // Another agent, by the same kind of rule, is not one this session can have been recognized by.
        ([.otherAgent, .search], EngineProgram.search.ofASession),
        // It could have been recognized by the helper as well, whichever of what it left that was.
        ([.helper, .search], .notKnown),
        ([.helper, .tmux, .search], .notKnown),
        ([.tmux, .helper, .search], .notKnown),
        // The table keeps four of the different programs it left, and the helper was the fifth.
        ([.shell, .node, .curl, .tmux, .helper, .search], .notKnown),
    ]

    @Test(arguments: neverKept)
    func `a session never kept has its root's last program only if no other can have been the one`(
        row: (programs: [EngineProgram], expected: SessionRootProgram)
    ) {
        var run = FirstFile()
        let root = run.world.start(700, row.programs[0])
        let server = run.world.start(701, .tmux, parent: root)
        run.run()
        run.exec(root, Array(row.programs.dropFirst()))
        run.world.exit(root)
        run.run()
        run.change(to: ToldFixture.matcher(.both, sequence: 2))

        let named = engineRoot(root, Self.listed)
        #expect(run.engine.answer(for: server)?.attribution.session == named)
        #expect(run.engine.sessions[named] == nil)
        #expect(run.program(server) == .some(row.expected))
    }
}
