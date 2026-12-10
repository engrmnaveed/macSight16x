// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// Streams and records that try to put a process in a session it is not in, or to break the engine.

@Suite("Session engine: hostile streams and records")
struct SessionEngineHostileTests {
    @Test func `a process on a reused root pid, and its children, never join the old session`() throws {
        var world = EngineWorld()
        let shell = world.start(501, .shell)
        let agent = world.start(700, .agent, parent: shell)
        world.tick()
        world.exit(agent)
        world.tick()
        let reused = world.start(700, .shell, parent: shell)
        let child = world.start(702, .curl, parent: reused)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        #expect(reused.pid == agent.pid && reused != agent)
        #expect(engine.answer(for: reused)?.attribution.session == nil)
        #expect(engine.answer(for: child)?.attribution.session == nil)
        #expect(try #require(engine.session(agent)).counts.joined == 0)
    }

    @Test func `a child naming a parent that started after it does not join`() {
        var world = EngineWorld()
        let agent = world.start(700, .agent, startedAt: 5000)
        let child = world.start(701, .curl, parent: agent, startedAt: 4000)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        #expect(engine.answer(for: child)?.attribution.session == nil)
        #expect(engine.answer(for: child)?.attribution.walkEnd == .parentNotOlder)
        #expect(engine.session(agent)?.counts.membersRunning == 0)
    }

    @Test(arguments: [
        ("/Users/example/dev/\u{202E}ipa-emca\u{0007}", "ipa-emca"),
        ("/Users/example/dev/acme\napi", "acme api"),
    ])
    func `a working folder with control and direction characters is shown without them`(path: String, shown: String) {
        var world = EngineWorld()
        let agent = world.start(700, .agent, cwd: path)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        #expect(engine.session(agent)?.project.finding.folder?.name == shown)
    }

    @Test func `a working folder that was cut, the root folder and the home folder are no project`() {
        var world = EngineWorld()
        let cut = world.start(700, .agent, cwd: "/Users/example/dev/" + String(repeating: "a", count: 5000))
        let root = world.start(701, .agent, cwd: "/")
        let home = world.start(702, .agent, cwd: "/Users/example")
        let unknown = world.start(703, .agent, cwd: nil)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        #expect(engine.session(cut)?.project.finding == .notKnown(.notReported))
        #expect(engine.session(root)?.project.finding == .noProject(.root))
        #expect(engine.session(home)?.project.finding == .noProject(.home))
        #expect(engine.session(unknown)?.project.finding == .notKnown(.notReported))
        #expect(engine.sessions.values.allSatisfy { $0.projectID == nil })
    }

    @Test func `a change of folder is counted and never moves the project`() throws {
        var world = EngineWorld()
        let agent = world.start(700, .agent, cwd: nil)
        world.tick()
        world.chdir(agent, "/Users/example/dev/acme-api")
        world.tick()
        world.chdir(agent, "/Users/example/dev/wider-scope")
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        let session = try #require(engine.session(agent))
        #expect(session.project.finding.folder?.name == "acme-api")
        #expect(session.project.directoryChanges == 1)
        #expect(session.projectID != nil)
    }

    @Test func `ten thousand children cause no evictions`() throws {
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        for batch in 0 ..< 100 {
            world.tick()
            for index in 0 ..< 100 {
                world.start(Int32(1000 + batch * 100 + index), .curl, parent: agent)
            }
            engine.run(world, from: &applied)
        }

        let session = try #require(engine.session(agent))
        #expect(session.counts.membersRunning == 10000)
        #expect(engine.memory.evictions == 0)
        #expect(engine.memory.count == 10001)
    }

    @Test func `events repeated, for processes never reported, after an exit or back in time claim nothing more`(
    ) throws {
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        let child = world.start(701, .curl, parent: agent)
        world.tick()
        world.exit(child)
        world.exit(agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        let end = try #require(engine.session(agent)?.end)
        let activity = engine.session(agent)?.activity

        // Every event again, an exit of an agent never reported, a change, an appearance and a later exit after the
        // exits, and a moment that goes back.
        var ghost = EngineWorld()
        ghost.now = -50
        ghost.started = 90000
        let unseen = ghost.start(800, .agent)
        ghost.exit(unseen)
        let late = try #require(world.records[agent])
        var again = try #require(world.records[child])
        again.exit = ProcessExit(time: world.time.addingTimeInterval(30), isExact: true)
        for event in world.events + [ghost.events[1], .changed(late), .appeared(late), .exited(again)] {
            engine.apply(event)
        }
        engine.settle()

        #expect(engine.sessions.count == 1)
        #expect(engine.session(agent)?.end == end)
        #expect(engine.session(agent)?.counts.joined == 1)
        #expect(engine.session(agent)?.activity == activity)
        #expect(engine.answer(for: unseen) == nil)
    }

    @Test(arguments: [Double.nan, -Double.infinity, Double.infinity, 1e300])
    func `absurd times break nothing and start one session`(time: Double) {
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        world.now = time
        let child = world.start(701, .agent, parent: agent)
        world.exit(child)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        #expect(engine.sessions.count == 1)
        // An exit dated far off is let go of by the table at once, and then nothing can ask about it.
        #expect(engine.answer(for: child).map { $0.attribution.session == engineRoot(agent) } ?? true)
        #expect(engine.session(agent)?.life == .running(heldOpenBy: .root))
        _ = engine.idleness(of: engineRoot(agent))
    }

    @Test func `nothing an engine prints holds a path, a folder or a program's name`() throws {
        let canary = "canary-Q7Z-private"
        var world = EngineWorld()
        let terminal = world.start(500, EngineProgram.signed(
            "/Applications/\(canary).app/Contents/MacOS/\(canary)", "com.example.terminal", team: "EXAMPLETM5"
        ))
        let agent = world.start(700, .agent, parent: terminal, cwd: "/Users/example/dev/\(canary)")
        world.start(701, .platform("/usr/bin/\(canary)"), parent: agent, cwd: "/Users/example/\(canary)")
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        let session = try #require(engine.session(agent))
        #expect(session.host.displayName == canary)

        let values: [Any] = [engine, session, engine.sessions, engine.answer(for: agent) as Any]
        for value in values {
            for text in ProjectFixture.representations(of: value) {
                #expect(!text.contains(canary), "A path or a name was printed.")
                #expect(!text.contains("/Users/example"), "A path was printed.")
            }
        }
    }
}
