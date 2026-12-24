// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// A session found by its program's path may begin before the program's signature is read. That signature, and nothing
// else, is added once it is there, as long as the root still runs that very program (actors-and-agents §4, "The root's
// program").

@Suite("Session engine: a root's signature that was not read when its session began")
struct SessionRootSignatureTests {
    static let unread = EngineProgram.pathAgent.unread.ofASession
    static let signed = EngineProgram.pathAgent.ofASession

    /// An agent known by its path, reported before its signature was read, and a tool it runs.
    struct Unread {
        var run: FirstFile
        let agent: ProcessKey
        let tool: ProcessKey
        let root: SessionRoot

        init(limits: SessionEngineLimits = .init(), file: AgentMatcher = EngineRegistry.matcher()) {
            run = FirstFile(file, limits: limits)
            agent = run.world.start(700, EngineProgram.pathAgent.unread)
            tool = run.world.start(701, .curl, parent: agent)
            run.run()
            root = engineRoot(agent, EngineRegistry.pathAgent, rule: .executablePath)
        }

        /// What every answer and the session itself give, each once.
        var programs: Set<SessionRootProgram?> {
            run.programs(naming: root).union([run.engine.sessions[root]?.rootProgram])
        }
    }

    @Test func `it is said to be missing, and the path is given`() throws {
        let fixture = Unread()

        #expect(fixture.programs == [Self.unread])
        let program = try #require(fixture.run.engine.answer(for: fixture.tool)?.rootProgram)
        #expect(program.isKnown)
        #expect(program.signing == .unknown(.notReported))
    }

    @Test func `once it is read, every answer has it, also of a process not resolved again`() {
        var fixture = Unread()
        fixture.run.exec(fixture.agent, [.pathAgent])

        #expect(fixture.programs == [Self.signed])
        #expect(fixture.run.program(fixture.tool) == .some(Self.signed))
    }

    @Test func `reading it leaves everything else of the session as it was, its latest activity too`() throws {
        var fixture = Unread()
        var expected = try #require(fixture.run.engine.sessions[fixture.root])
        fixture.run.exec(fixture.agent, [.pathAgent])

        expected.rootProgram = Self.signed
        #expect(fixture.run.engine.sessions[fixture.root] == expected)
    }

    @Test func `the answers have it after the session was dropped too`() {
        var limits = SessionEngineLimits()
        limits.endedSessionLimit = 0
        var fixture = Unread(limits: limits)
        fixture.run.world.exit(fixture.tool)
        fixture.run.run()
        fixture.run.exec(fixture.agent, [.pathAgent])
        fixture.run.world.exit(fixture.agent)
        fixture.run.run()

        #expect(fixture.run.engine.sessions.isEmpty)
        #expect(fixture.run.programs(naming: fixture.root) == [Self.signed])
        #expect(fixture.run.program(fixture.tool) == .some(Self.signed))
    }

    @Test func `it may come with the root's exit`() {
        var fixture = Unread()
        fixture.run.world.records[fixture.agent]?.signing = EngineProgram.pathAgent.signing
        fixture.run.world.exit(fixture.agent)
        fixture.run.run()

        #expect(fixture.run.engine.answer(for: fixture.agent)?.attribution.session == fixture.root)
        #expect(fixture.programs == [Self.signed])
    }

    /// Another file at the path agent's place.
    static let otherFile = EngineProgram(path: EngineProgram.pathAgent.path, signing: EngineProgram.node.signing)

    /// What the root ran after its session began, one after the other, when it had left its first program before any
    /// signature was read.
    static let replaced: [[EngineProgram]] = [
        [.shell],
        [.otherAgent],
        [.unreadable],
        // Back at the path: it may be another file by then.
        [.shell, .pathAgent],
        [.shell, .pathAgent.unread, .pathAgent],
        [.shell, .node, .curl, .tmux, .bot, .pathAgent],
        [.shell, otherFile],
    ]

    @Test(arguments: replaced)
    func `a root that ran another program before it was read never gets one`(programs: [EngineProgram]) {
        var fixture = Unread()
        fixture.run.exec(fixture.agent, programs)

        #expect(fixture.programs == [Self.unread])
    }

    @Test func `within one moment too, a program that was replaced gets none`() {
        var fixture = Unread()
        fixture.run.world.exec(fixture.agent, .shell)
        fixture.run.world.exec(fixture.agent, .pathAgent)
        fixture.run.run()

        #expect(fixture.programs == [Self.unread])
    }

    /// How many programs the process ran before the agent's, what it ran once the session had begun, and whether the
    /// signature is added. The table keeps the first four different programs a process left.
    struct Many {
        var before: Int
        var after: [EngineProgram]
        var isAdded: Bool
    }

    static let manyPrograms = [
        Many(before: 4, after: [.pathAgent], isAdded: true),
        // The agent's program was the fifth it left.
        Many(before: 4, after: [.shell, .pathAgent], isAdded: false),
        // It never left it, but nothing the table kept says so.
        Many(before: 5, after: [.pathAgent], isAdded: false),
    ]

    @Test(arguments: manyPrograms)
    func `where more programs were left than are kept, none is added`(row: Many) throws {
        let before = SessionEngineReplacedProgramTests.shells.prefix(row.before)
        var run = FirstFile.whole()
        let process = try run.world.start(700, #require(before.first))
        run.run()
        run.exec(process, before.dropFirst() + [EngineProgram.pathAgent.unread] + row.after)

        let root = engineRoot(process, EngineRegistry.pathAgent, rule: .executablePath)
        #expect(run.programs(naming: root) == [row.isAdded ? Self.signed : Self.unread])
    }

    @Test func `one that was read is never replaced by another`() {
        var fixture = Unread()
        fixture.run.exec(fixture.agent, [.pathAgent, Self.otherFile, .pathAgent.unread, Self.otherFile])

        #expect(fixture.programs == [Self.signed])
    }

    @Test func `an agent's program whose signature shows another team's keeps its session, and has that signature`() {
        // The path rule is the weaker evidence: anything at the path is taken for the agent.
        var run = FirstFile(EngineRegistry.matcher(agentPath: true))
        let agent = run.world.start(700, EngineProgram.atTheAgentsPath.unread)
        run.run()
        run.exec(agent, [.atTheAgentsPath])
        let root = engineRoot(agent, rule: .executablePath)

        #expect(run.engine.sessions[root]?.rootProgram == EngineProgram.atTheAgentsPath.ofASession)
        #expect(run.programs(naming: root) == [EngineProgram.atTheAgentsPath.ofASession])
    }

    @Test func `a signature that shows the program to be another agent's is added to the session it began`() throws {
        // The process is in the other agent's session from then on, and so is what it started since it ran the program
        // (`SessionLateReadingTests`); the first was of this same program all along.
        var run = FirstFile.whole()
        let other = EngineProgram(path: EngineProgram.pathAgent.path, signing: EngineProgram.otherAgent.signing)
        let agent = run.world.start(700, other.unread)
        let tool = run.world.start(701, .curl, parent: agent)
        run.run()
        run.exec(agent, [other])

        let first = engineRoot(agent, EngineRegistry.pathAgent, rule: .executablePath)
        let second = engineRoot(agent, EngineRegistry.otherAgent)
        #expect(try #require(run.engine.sessions[first]).rootNowIn == second)
        #expect(run.engine.sessions[first]?.rootProgram == other.ofASession)
        #expect(run.engine.answer(for: tool)?.attribution.session == second)
        #expect([agent, tool].map { run.program($0) } == [other.ofASession, other.ofASession])
    }

    @Test func `a reader is told of it once, as a change that keeps the contract`() {
        var seam = SessionSeam(engine: Engine.fixture(opened: false))
        seam.subscribe(1)
        var world = EngineWorld()
        let agent = world.start(700, EngineProgram.pathAgent.unread)
        seam.apply(world.events[0])
        seam.apply(.resynchronized)
        world.tick()
        world.exec(agent, .pathAgent)
        seam.apply(world.events[1])
        seam.settle()
        world.tick()
        world.exec(agent, .pathAgent)
        seam.apply(world.events[2])
        seam.settle()

        var given: [SessionEvent] = []
        while let event = seam.next(for: 1) {
            given.append(event)
        }
        let programs = given.compactMap { event -> SessionRootProgram? in
            guard case let .changed(session, _) = event else { return nil }
            return session.rootProgram
        }
        #expect(SessionStreamAudit.rules(in: given).isEmpty)
        #expect(programs == [Self.signed])
    }

    @Test func `a path that was not reported at the start is not added later`() {
        var run = FirstFile.whole()
        let pathless = EngineProgram(path: .unknown(.notReported), signing: EngineProgram.agent.signing)
        let agent = run.world.start(700, pathless)
        run.run()
        run.exec(agent, [.agent])

        #expect(run.programs(naming: engineRoot(agent)) == [pathless.ofASession])
    }
}
