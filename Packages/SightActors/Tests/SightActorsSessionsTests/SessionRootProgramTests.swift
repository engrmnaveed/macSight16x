// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// The program a session was recognized by goes out with every answer about the session: the one its root process ran
// when the engine found the session, or that it is not known (actors-and-agents §4, "The root's program").

extension EngineProgram {
    /// The program as a session has it.
    var ofASession: SessionRootProgram {
        SessionRootProgram(path: path, signing: signing)
    }

    /// The agent's program again, in another place: the same agent, by the same rule.
    static let agentElsewhere = EngineProgram(
        path: .known(ObservedString("/opt/example/versions/2/example-agent")), signing: agent.signing
    )
}

extension FirstFile {
    /// A world under the whole fixture file.
    static func whole(limits: SessionEngineLimits = .init()) -> FirstFile {
        FirstFile(EngineRegistry.matcher(), limits: limits)
    }

    /// The root's program in the answer for a process; the outer `nil` when the engine has no answer for it.
    func program(_ key: ProcessKey) -> SessionRootProgram?? {
        engine.answer(for: key).map(\.rootProgram)
    }

    /// The programs that the answers naming a session give, each once.
    func programs(naming root: SessionRoot) -> Set<SessionRootProgram?> {
        Set(world.records.keys.compactMap { engine.answer(for: $0) }
            .filter { $0.attribution.session == root }
            .map(\.rootProgram))
    }
}

@Suite("Session engine: the program a session was recognized by")
struct SessionRootProgramTests {
    /// An agent under a shell, a server the agent started, and a tool under the server.
    struct Family {
        var run: FirstFile
        let shell: ProcessKey
        let agent: ProcessKey
        let server: ProcessKey
        let tool: ProcessKey

        init(_ program: EngineProgram = .agent, limits: SessionEngineLimits = .init()) {
            run = .whole(limits: limits)
            shell = run.world.start(600, .shell)
            agent = run.world.start(700, program, parent: shell)
            server = run.world.start(701, .tmux, parent: agent)
            tool = run.world.start(702, .curl, parent: server)
            run.run()
        }

        /// Ends these processes, one moment after the other.
        mutating func exit(_ keys: ProcessKey...) {
            for key in keys {
                run.world.exit(key)
                run.run()
            }
        }
    }

    // MARK: - From the start

    @Test func `the root's own answer and a member's give the program, and so does the session`() throws {
        let family = Family()
        let expected = EngineProgram.agent.ofASession

        #expect(try #require(family.run.engine.session(family.agent)).rootProgram == expected)
        for process in [family.agent, family.server, family.tool] {
            #expect(family.run.program(process) == .some(expected))
        }
        #expect(family.run.program(family.shell) == .some(nil), "An answer of no session has no root.")
    }

    /// What a root runs in its place, after the session began.
    static let later: [EngineProgram] = [
        .shell, .otherAgent, .bot, .pathAgent, .agentElsewhere, .atTheAgentsPath, .unreadable,
        EngineProgram.agent.unread,
    ]

    @Test(arguments: later)
    func `a root that runs another program leaves every answer about its session as it was`(program: EngineProgram) {
        var family = Family()
        let root = engineRoot(family.agent)
        family.run.exec(family.agent, [program])
        let child = family.run.world.start(703, .curl, parent: family.agent)
        let below = family.run.world.start(704, .curl, parent: family.server)
        family.run.run()

        #expect(family.run.programs(naming: root) == [EngineProgram.agent.ofASession])
        #expect(family.run.engine.sessions[root]?.rootProgram == EngineProgram.agent.ofASession)
        #expect(family.run.program(below) == .some(EngineProgram.agent.ofASession))
        // What the root runs now is a session of its own if it is another agent, and that one has its own program.
        if let own = family.run.engine.answer(for: child)?.attribution.session, own != root {
            #expect(family.run.programs(naming: own) == [program.ofASession])
        }
    }

    @Test func `a root that runs one program after another, and its first again, still gives its first`() {
        var family = Family()
        family.run.exec(family.agent, Self.later + [.agent, .agentElsewhere])

        #expect(family.run.programs(naming: engineRoot(family.agent)) == [EngineProgram.agent.ofASession])
    }

    @Test func `a process that was something else before it ran the agent gives the agent's program`() {
        var run = FirstFile.whole()
        let process = run.world.start(700, .shell)
        run.run()
        run.exec(process, [.otherAgent, .agent])

        let before = engineRoot(process, EngineRegistry.otherAgent)
        #expect(run.programs(naming: before).isEmpty, "No answer names it now.")
        #expect(run.engine.sessions[before]?.rootProgram == EngineProgram.otherAgent.ofASession)
        #expect(run.program(process) == .some(EngineProgram.agent.ofASession))
    }

    @Test func `a change of registry file leaves the program as it was`() {
        var family = Family()
        family.run.change(to: EngineRegistry.matcher(sequence: 2, agent: false))
        family.run.world.start(703, .curl, parent: family.server)
        family.run.run()

        let named = family.run.programs(naming: engineRoot(family.agent))
        #expect(named == [EngineProgram.agent.ofASession])
        #expect(family.run.engine.session(family.agent)?.rootProgram == EngineProgram.agent.ofASession)
    }

    @Test func `a session of a program the person called an agent has it, also once they take that back`() {
        var world = EngineWorld()
        let agent = world.start(700, .helper)
        let tool = world.start(701, .curl, parent: agent)
        var engine = ToldEngine.fixture(ToldFixture.recognizer(said: .agent))
        var applied = 0
        engine.run(world, from: &applied)
        let root = engineRoot(agent, ToldFixture.told)
        #expect(engine.sessions[root]?.rootProgram == EngineProgram.helper.ofASession)
        #expect(engine.answer(for: tool)?.rootProgram == EngineProgram.helper.ofASession)

        engine.replaceRecognizer(ToldFixture.recognizer(said: nil))
        engine.settle()

        #expect(engine.answer(for: tool)?.attribution.session == root)
        #expect(engine.answer(for: tool)?.rootProgram == EngineProgram.helper.ofASession)
    }

    // MARK: - Two sessions

    @Test func `two sessions of one program each have it, and what one root does later is its own`() {
        var run = FirstFile.whole()
        let first = run.world.start(700, .agent)
        let second = run.world.start(710, .agentElsewhere)
        let third = run.world.start(720, .agent)
        run.run()
        run.exec(first, [.shell])
        let below = [first, second, third].enumerated().map { index, root in
            run.world.start(Int32(730 + index), .curl, parent: root)
        }
        run.run()

        #expect(run.engine.sessions.count == 3)
        #expect(below.map { run.program($0) } == [
            EngineProgram.agent.ofASession, EngineProgram.agentElsewhere.ofASession, EngineProgram.agent.ofASession,
        ])
    }

    @Test func `an agent inside another's session has its own root's program`() {
        var family = Family()
        let inner = family.run.world.start(710, .otherAgent, parent: family.server)
        let tool = family.run.world.start(711, .curl, parent: inner)
        family.run.run()

        #expect(family.run.program(inner) == .some(EngineProgram.otherAgent.ofASession))
        #expect(family.run.program(tool) == .some(EngineProgram.otherAgent.ofASession))
        #expect(family.run.program(family.tool) == .some(EngineProgram.agent.ofASession))
    }

    // MARK: - After the root

    @Test func `the answers still give it after the root exited and after its record left the table`() {
        // With room for one exited record, the root's goes when the server exits.
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var family = Family(limits: limits)
        let expected = EngineProgram.agent.ofASession
        family.exit(family.agent)
        #expect(family.run.program(family.server) == .some(expected))
        family.exit(family.server)
        #expect(family.run.engine.table.process(family.agent) == nil)
        let late = family.run.world.start(703, .curl, parent: family.tool)
        family.run.run()

        #expect(family.run.engine.answer(for: late)?.attribution.session == engineRoot(family.agent))
        #expect([family.tool, late].map { family.run.program($0) } == [expected, expected])
    }

    @Test func `the answers still give it after the session was dropped`() {
        var limits = SessionEngineLimits()
        limits.endedSessionLimit = 0
        var family = Family(limits: limits)
        family.exit(family.agent, family.server, family.tool)

        #expect(family.run.engine.sessions.isEmpty && family.run.engine.endedSessionsDropped == 1)
        for process in [family.agent, family.server, family.tool] {
            #expect(family.run.program(process) == .some(EngineProgram.agent.ofASession))
        }
    }

    /// What the root ran in its place before it exited, and whether its last record still tells the first program.
    static let ranBeforeTheEnd: [(programs: [EngineProgram], isKnown: Bool)] = [
        ([], true),
        // The agent again, from another place: the record fits the session and is not its program.
        ([.agentElsewhere], false),
        ([.shell], false),
        ([.otherAgent], false),
        ([.shell, .node, .curl, .tmux, .bot, .agentElsewhere], false),
    ]

    @Test(arguments: ranBeforeTheEnd)
    func `a process that first names a dropped session gives its program, or says that it is not known`(
        row: (programs: [EngineProgram], isKnown: Bool)
    ) {
        // Nothing holds the program any more but the answers of before: the late process has only the root's record.
        var limits = SessionEngineLimits()
        limits.endedSessionLimit = 0
        var family = Family(limits: limits)
        family.run.exec(family.agent, row.programs)
        family.exit(family.agent, family.tool, family.server)
        #expect(family.run.engine.sessions[engineRoot(family.agent)] == nil)
        let late = family.run.world.start(703, .curl, parent: family.server)
        family.run.run()

        #expect(family.run.engine.answer(for: late)?.attribution.session == engineRoot(family.agent))
        #expect(family.run.program(late) == .some(row.isKnown ? EngineProgram.agent.ofASession : .notKnown))
        #expect(family.run.program(family.server) == .some(EngineProgram.agent.ofASession))
    }

    // MARK: - What a value says

    @Test func `not known is a value of its own, and a program told by one fact is known`() {
        #expect(!SessionRootProgram.notKnown.isKnown)
        #expect(SessionRootProgram.notKnown == EngineProgram.unreadable.ofASession)
        #expect(EngineProgram.pathAgent.unread.ofASession.isKnown)
        #expect(EngineProgram(path: .unknown(.notReported), signing: EngineProgram.agent.signing).ofASession.isKnown)
    }

    @Test func `nothing printed of it holds a path, a team or an identifier`() throws {
        let canary = "canary-K4W-private"
        var run = FirstFile.whole()
        let signed = EngineProgram.signed("/Users/example/\(canary)/agent", "com.example.agent", team: "EXAMPLETM1")
        let agent = run.world.start(700, signed)
        run.run()
        let answer = try #require(run.engine.answer(for: agent))
        let program = try #require(answer.rootProgram)
        #expect(program == signed.ofASession)

        for value in [answer, program, program.path, program.signing] as [Any] {
            for text in ProjectFixture.representations(of: value) {
                for held in [canary, "/Users/", "EXAMPLETM1", "com.example.agent"] {
                    #expect(!text.contains(held), "Observed text was printed.")
                }
            }
        }
    }
}
