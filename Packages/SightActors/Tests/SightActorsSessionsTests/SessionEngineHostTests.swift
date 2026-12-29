// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// Whether what a session was started from still runs (`AgentSession.hostHasExited`), so that nobody says of a session
/// that it runs inside an app that has quit (actors-and-agents §4, "Host app").
@Suite("Session engine: a host that exits")
struct SessionEngineHostTests {
    /// An agent in a shell under some program, as the engine has it, and a program beside them that is no one's.
    struct Hosted {
        var world = EngineWorld()
        var engine: Engine
        let host: ProcessKey
        let shell: ProcessKey
        let agent: ProcessKey
        let beside: ProcessKey
        private var applied = 0

        init(
            by program: EngineProgram = .terminal,
            agent reported: EngineProgram = .agent,
            limits: SessionEngineLimits = SessionEngineLimits()
        ) {
            engine = Engine.fixture(limits: limits)
            host = world.start(500, program, cwd: "/")
            shell = world.start(501, .shell, parent: host)
            agent = world.start(700, reported, parent: shell)
            beside = world.start(900, .curl)
            run()
        }

        mutating func run() {
            engine.run(world, from: &applied)
        }

        /// What the engine says of the host's exit, or `nil` where it has no session.
        var hostHasExited: Bool? {
            engine.session(agent)?.hostHasExited
        }
    }

    /// How the engine can come to know that a process has exited.
    enum Way: CaseIterable {
        case seen
        /// Seen, and the table held too many exits to keep this one to the end of its moment.
        case seenAndLetGo
        case restatedByAResync
        case leftOutOfAResync
        /// The same, by a table that keeps no more exits.
        case leftOutAndLetGo
    }

    @Test(arguments: Way.allCases, [EngineProgram.terminal, .tmux])
    func `a host that exits is said to have, and its session goes on`(way: Way, program: EngineProgram) throws {
        var limits = SessionEngineLimits()
        if way == .seenAndLetGo || way == .leftOutAndLetGo {
            limits.exitedLimit = 1
        }
        var hosted = Hosted(by: program, limits: limits)
        let found = try #require(hosted.engine.session(hosted.agent)?.host)
        #expect(found.process == hosted.host && hosted.hostHasExited == false)

        hosted.world.tick()
        switch way {
        case .seen, .seenAndLetGo:
            hosted.world.exit(hosted.host)
            hosted.world.exit(hosted.beside)
            hosted.run()
        case .restatedByAResync, .leftOutOfAResync, .leftOutAndLetGo:
            let records = [hosted.shell, hosted.agent].compactMap { hosted.world.records[$0] }
            hosted.world.exit(hosted.host)
            let exit = way == .restatedByAResync ? hosted.world.events.suffix(1) : []
            try SessionEngineResyncTests.resync(
                &hosted.engine, &hosted.world, restating: records.map(ProcessEvent.appeared) + exit
            )
        }
        #expect((hosted.engine.table.process(hosted.host) == nil) == (limits.exitedLimit == 1), "\(way)")

        let session = try #require(hosted.engine.session(hosted.agent))
        #expect(session.hostHasExited && session.host == found)
        #expect(session.life == .running(heldOpenBy: .root))
        #expect(hosted.engine.hostedBy.isEmpty)
    }

    /// An agent known only once its signature is read, after its terminal quit: the host is found through its record.
    @Test func `a host that had exited when its session was found is said to have from the first`() {
        var hosted = Hosted(agent: EngineProgram.agent.unread)
        hosted.world.tick()
        hosted.world.exit(hosted.host)
        hosted.run()
        #expect(hosted.hostHasExited == nil)
        hosted.world.exec(hosted.agent, .agent)
        hosted.run()
        #expect(hosted.engine.session(hosted.agent)?.host.displayName == "Example Terminal")
        #expect(hosted.hostHasExited == true && hosted.engine.hostedBy.isEmpty)
    }

    @Test func `another program's exit, and another number's, says nothing of the host`() {
        var hosted = Hosted()
        hosted.world.tick()
        hosted.world.exit(hosted.shell)
        hosted.world.exit(hosted.beside)
        hosted.run()
        #expect(hosted.hostHasExited == false)
        // The host's number is given to another process, which exits: it is not the host's.
        hosted.world.tick()
        hosted.world.exit(hosted.world.start(500, .curl, startedAt: 9_000_000))
        hosted.run()
        #expect(hosted.hostHasExited == false)
    }

    @Test func `where no process hosts a session, none has exited`() throws {
        var world = EngineWorld()
        let byLaunchd = world.start(700, .agent)
        let unknown = world.start(701, .agent, unknownParent: true)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        for agent in [byLaunchd, unknown] {
            let session = try #require(engine.session(agent))
            #expect(session.host.process == nil && !session.hostHasExited)
        }
        #expect(engine.hostedBy.isEmpty)
    }

    /// The one change is told to who reads the sessions, once.
    @Test func `a reader is told that a host has exited, as of any other change`() {
        var driver = SeamDriver()
        driver.subscribe(1)
        let terminal = driver.world.start(500, .terminal)
        let agent = driver.world.start(700, .agent, parent: terminal)
        driver.run()
        #expect(driver.read(1).last?.session?.hostHasExited == false)
        driver.world.tick()
        driver.world.exit(terminal)
        driver.run()
        let told = driver.read(1)
        #expect(SeamDriver.shape(told) == ["changed 700"] && told.last?.session?.hostHasExited == true)
        driver.world.tick(600)
        driver.world.exit(driver.world.start(800, .shell, parent: agent))
        driver.run()
        #expect(driver.session(agent)?.hostHasExited == true && driver.violations(1).isEmpty)
    }

    @Test func `the host of a session let go of is followed no more`() {
        var limits = SessionEngineLimits()
        limits.endedSessionLimit = 1
        var hosted = Hosted(limits: limits)
        for pid in Int32(701) ..< 704 {
            hosted.world.tick()
            hosted.world.exit(hosted.world.start(pid, .agent, parent: hosted.shell))
            hosted.run()
        }
        #expect(hosted.engine.endedSessionsDropped == 2)
        #expect(hosted.engine.hostedBy.mapValues { Set($0.map(\.process.pid)) } == [hosted.host: [700, 703]])
    }
}
