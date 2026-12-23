// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// The person's answer in the session engine (docs/engineering/actors-and-agents.md §5): an answer that adds a program
// to what is recognized, or takes one from it, is to the engine what a change of registry file is. A change of kind
// alone is not: `SessionEngineToldKindTests`.

private typealias Fixture = ToldFixture

@Suite("Session engine: what the person said")
struct SessionEngineToldTests {
    /// A shell, the helper in it, a tool of the helper's, and an agent of the registry's beside them.
    struct Scene {
        var world = EngineWorld()
        var engine: ToldEngine
        var applied = 0
        let shell: ProcessKey
        let helper: ProcessKey
        let tool: ProcessKey
        let agent: ProcessKey

        init(_ recognizer: ToldRecognizer) {
            shell = world.start(600, .shell)
            helper = world.start(700, .helper, parent: shell)
            tool = world.start(701, .curl, parent: helper)
            agent = world.start(800, .agent, parent: shell)
            engine = ToldEngine.fixture(recognizer)
            engine.run(world, from: &applied)
        }

        mutating func run() {
            engine.run(world, from: &applied)
        }

        /// Changes the recognizer on a stream that is quiet.
        mutating func change(to recognizer: ToldRecognizer) {
            engine.replaceRecognizer(recognizer)
            engine.settle()
        }

        func session(of process: ProcessKey) -> SessionRoot? {
            engine.answer(for: process)?.attribution.session
        }
    }

    @Test(arguments: [(PersonsAnswer.agent, SessionKind.agent), (.bot, .bot)])
    func `an answer reaches the running program at once, and what it starts afterwards`(
        answer: PersonsAnswer,
        kind: SessionKind
    ) throws {
        var scene = Scene(Fixture.recognizer(said: nil))
        #expect(scene.session(of: scene.helper) == nil)

        scene.change(to: Fixture.recognizer(said: answer))
        scene.world.tick()
        let later = scene.world.start(702, .git, parent: scene.helper)
        scene.run()

        let root = engineRoot(scene.helper, Fixture.told)
        for process in [scene.helper, scene.tool, later] {
            #expect(scene.session(of: process) == root)
        }
        let session = try #require(scene.engine.sessions[root])
        #expect(session.agent == SessionAgentFacts(kind: kind, surface: nil, defaultScope: nil))
        #expect(session.life == .running(heldOpenBy: .root))
        #expect(session.counts.membersRunning == 2)
        #expect(!session.firstSeenIsStart, "it ran before anyone said so")
        // The cost: what runs may have been started inside a session nobody knew of then.
        #expect(!session.chain.isComplete)
        #expect(scene.engine.session(scene.agent)?.chain.isComplete == false)
    }

    @Test func `an answer known before the program starts is no change, and leaves nothing in doubt`() throws {
        let scene = Scene(Fixture.recognizer(said: .agent))
        let session = try #require(scene.engine.session(scene.helper, Fixture.told))

        #expect(session.chain.isComplete)
        #expect(session.firstSeenIsStart)
        #expect(scene.engine.doubts.values.allSatisfy { !$0 })
    }

    @Test func `just an app about a program nobody knows is no change of file`() {
        let file = Fixture.onlyMatcher(.nothing)
        var scene = Scene(ToldRecognizer(file, answers: [:]))
        let before = scene.engine

        scene.change(to: ToldRecognizer(file, answers: [Fixture.helper: .app]))

        #expect(scene.engine.sessions == before.sessions)
        #expect(scene.engine.doubts == before.doubts)
        // It is taken in all the same: the answer is there to be asked for.
        #expect(scene.engine.recognizer.answer(about: Fixture.record(.helper)) == .app)
        #expect(scene.engine.memory.registryChanges == 0)
    }

    @Test func `confirming what the registry says of a running agent leaves nothing in doubt`() {
        var scene = Scene(Fixture.recognizer(.agent, said: nil))
        let before = scene.engine

        scene.change(to: Fixture.recognizer(.agent, said: .agent))

        #expect(scene.engine.sessions == before.sessions)
        #expect(scene.engine.sessions.values.allSatisfy { $0.chain.isComplete })
        #expect(scene.engine.doubts == before.doubts)
    }

    @Test func `a program told to be an app inside an agent's session stays that agent's work`() {
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        let helper = world.start(701, .helper, parent: agent)
        let tool = world.start(702, .curl, parent: helper)
        var engine = ToldEngine.fixture(Fixture.recognizer(said: .app))
        var applied = 0
        engine.run(world, from: &applied)

        #expect(engine.answer(for: helper)?.attribution.session == engineRoot(agent))
        #expect(engine.answer(for: tool)?.attribution.session == engineRoot(agent))
    }

    @Test func `a program told to be an agent inside an agent's session has one of its own inside it`() throws {
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        let helper = world.start(701, .helper, parent: agent)
        var engine = ToldEngine.fixture(Fixture.recognizer(said: .agent))
        var applied = 0
        engine.run(world, from: &applied)

        let session = try #require(engine.session(helper, Fixture.told))
        #expect(session.chain == SessionChain(sessions: [engineRoot(agent)], leftOut: 0, isComplete: true))
    }

    @Test func `taking an answer back leaves the session that runs, and counts for the next run`() throws {
        var scene = Scene(Fixture.recognizer(said: .agent))
        let root = engineRoot(scene.helper, Fixture.told)

        scene.change(to: Fixture.recognizer(said: nil))
        scene.world.tick()
        let later = scene.world.start(702, .git, parent: scene.helper)
        let next = scene.world.start(710, .helper, parent: scene.shell)
        scene.run()
        #expect(scene.engine.sessions[root]?.life == .running(heldOpenBy: .root))
        #expect(scene.session(of: scene.helper) == root)
        #expect(scene.session(of: later) == root)
        #expect(scene.session(of: next) == nil)

        // The session ends with its root, as any other.
        scene.world.tick()
        scene.world.exit(scene.helper)
        scene.run()
        #expect(scene.engine.sessions[root]?.life.isEnded == true)
        // The next run is known to be in no session: an agent the file in use does not know is not one it missed.
        #expect(try !#require(scene.engine.answer(for: next)).mayHaveLostSession)
    }

    @Test func `an answer given again after it was taken back leads to the same key`() {
        var scene = Scene(Fixture.recognizer(said: .agent))
        scene.change(to: Fixture.recognizer(said: nil))
        scene.change(to: Fixture.recognizer(said: .agent))

        #expect(scene.session(of: scene.helper) == engineRoot(scene.helper, Fixture.told))
        #expect(scene.engine.sessions.count == 2)
    }

    @Test func `just an app about an agent the registry knows leaves its session, and starts none afterwards`() {
        var scene = Scene(Fixture.recognizer(.agent, said: nil))
        let root = engineRoot(scene.helper, Fixture.listed)
        #expect(scene.session(of: scene.helper) == root)

        scene.change(to: Fixture.recognizer(.agent, said: .app))
        scene.world.tick()
        let next = scene.world.start(710, .helper, parent: scene.shell)
        scene.run()

        #expect(scene.session(of: scene.helper) == root)
        #expect(scene.session(of: next) == nil)

        // Called a bot after all, it is one at once: the run that was in no session, and what it starts.
        scene.change(to: Fixture.recognizer(.agent, said: .bot))
        #expect(scene.session(of: next) == engineRoot(next, Fixture.listed))
        #expect(scene.engine.session(next, Fixture.listed)?.agent?.kind == .bot)
    }

    @Test func `a file that comes to know the program names what runs next, and keeps what the person said`() throws {
        var scene = Scene(Fixture.recognizer(said: .bot))
        scene.change(to: Fixture.recognizer(.agent, sequence: 2, said: .bot))
        scene.world.tick()
        let next = scene.world.start(710, .helper, parent: scene.shell)
        scene.run()

        #expect(
            scene.engine.session(next, Fixture.listed)?.agent
                == SessionAgentFacts(kind: .bot, surface: .cli, defaultScope: .modelOnly)
        )
        // What runs already is recognized as another agent now, so it has a session of that agent's inside its own, as
        // at any change of file that gives a program another key.
        let nested = try #require(scene.engine.session(scene.helper, Fixture.listed))
        #expect(nested.chain.sessions == [engineRoot(scene.helper, Fixture.told)])

        // A later file that drops the entry: the answer counts again, under the key it had.
        scene.change(to: Fixture.recognizer(sequence: 3, said: .bot))
        scene.world.tick()
        let last = scene.world.start(720, .helper, parent: scene.shell)
        scene.run()
        #expect(scene.session(of: last) == engineRoot(last, Fixture.told))
    }

    @Test func `a program whose signature is read late is an agent from then on, never before`() {
        var world = EngineWorld()
        let helper = world.start(700, EngineProgram.helper.unread)
        var engine = ToldEngine.fixture(Fixture.recognizer(said: .agent))
        var applied = 0
        engine.run(world, from: &applied)
        #expect(engine.answer(for: helper)?.attribution.session == nil)

        world.tick()
        world.exec(helper, .helper)
        engine.run(world, from: &applied)
        #expect(engine.answer(for: helper)?.attribution.session == engineRoot(helper, Fixture.told))
    }

    @Test func `a session begun by an agent's path stays, whatever its signature says when it is read later`() {
        /// Whether a program is in a session of the agent whose path it is at, once its signature is known.
        func isInSession(
            _ program: EngineProgram,
            of agent: AgentKey,
            readLate: Bool,
            by recognizer: ToldRecognizer
        ) -> Bool {
            var world = EngineWorld()
            let process = world.start(700, readLate ? program.unread : program)
            if readLate {
                world.tick()
                world.exec(process, program)
            }
            var engine = ToldEngine.fixture(recognizer)
            var applied = 0
            engine.run(world, from: &applied)
            engine.settle()
            return engine.answer(for: process)?.attribution.session
                == SessionRoot(process: process, agent: agent, rule: .executablePath)
        }

        // "Just an app" about a program at the place of an agent known by its path alone.
        let told = EngineProgram(path: EngineProgram.pathAgent.path, signing: EngineProgram.helper.signing)
        let app = Fixture.recognizer(said: .app)
        #expect(!isInSession(told, of: EngineRegistry.pathAgent, readLate: false, by: app))
        #expect(isInSession(told, of: EngineRegistry.pathAgent, readLate: true, by: app))
        // The same with nothing said: another team's program where an agent of a known team belongs.
        let file = ToldRecognizer(EngineRegistry.matcher(agentPath: true), answers: [:])
        #expect(!isInSession(.atTheAgentsPath, of: EngineRegistry.agent, readLate: false, by: file))
        #expect(isInSession(.atTheAgentsPath, of: EngineRegistry.agent, readLate: true, by: file))
    }

    @Test func `a told agent gives no evidence of running unattended, and a listed one does`() throws {
        // Started by `launchd` and seen for two days: evidence for an agent used in a terminal.
        let later = EngineWorld.base.addingTimeInterval(2 * 24 * 60 * 60)
        func evidence(_ recognizer: ToldRecognizer, _ key: AgentKey) throws -> UnattendedEvidence? {
            var world = EngineWorld()
            let helper = world.start(700, .helper)
            var engine = ToldEngine.fixture(recognizer)
            var applied = 0
            engine.run(world, from: &applied)
            return try #require(engine.session(helper, key)).unattended(at: later)
        }

        #expect(try evidence(Fixture.recognizer(said: .bot), Fixture.told) == nil)
        #expect(try evidence(Fixture.recognizer(.agent, said: .bot), Fixture.listed)?.isAny == true)
    }

    @Test func `the seam tells its readers of an answer at once, and watches the program's processes`() {
        var world = EngineWorld()
        let helper = world.start(700, .helper)
        var seam = SessionSeam(engine: ToldEngine.fixture(Fixture.recognizer(said: nil), opened: false))
        for event in [.resynchronized] + world.events {
            seam.apply(event)
        }
        seam.settle()
        seam.subscribe(1)
        while seam.next(for: 1) != nil {}
        #expect(seam.attention.focus.isEmpty)

        seam.replaceRecognizer(Fixture.recognizer(said: .agent))
        seam.settle()

        guard case let .opened(session, _) = seam.next(for: 1) else {
            Issue.record("no session was told of")
            return
        }
        #expect(session.root == engineRoot(helper, Fixture.told))
        #expect(seam.attention.focus.contains(helper))
    }
}
