// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

// An ended session takes no new agent process (actors-and-agents §2 step 3). The memory's owner marks a session ended
// when its end rule says so; a process that would then join it by running its agent, or stay in it while it runs the
// agent in place of something else, starts a session of its own inside it.

@Suite("A session marked ended takes no new agent process")
struct LineageEndedSessionTests {
    /// An agent that started a multiplexer's server, resolved while both ran; then the agent exited.
    struct LeftRunning {
        var tree = Tree()
        var memory = AttributionMemory()
        let agent: ProcessKey
        let server: ProcessKey

        init() {
            let shell = Fixture.terminalShell(in: &tree)
            agent = tree.add(700, at: 20, parent: shell, .agent)
            server = tree.add(701, at: 21, parent: agent, .tmux)
            _ = Fixture.resolver.resolve(server, in: tree.snapshot, memory: &memory)
            tree.markExited(agent, at: 30)
        }

        var session: SessionRoot {
            Fixture.root(agent)
        }

        mutating func resolve(_ key: ProcessKey) -> Attribution {
            Fixture.resolver.resolve(key, in: tree.snapshot, memory: &memory)
        }
    }

    @Test func `an agent run again in a server an ended session left running starts a session inside it`() {
        var world = LeftRunning()
        world.memory.markEnded(world.session)
        let again = world.tree.add(702, at: 40, parent: world.server, .agent)

        let answer = world.resolve(again)

        #expect(answer.actor == Fixture.session(again))
        #expect(answer.enclosing == Fixture.inside(world.session))
        #expect(world.memory.session(of: again) == Fixture.root(again))
        // The server stays in the session that ended, as a tool the agent left running.
        #expect(world.memory.session(of: world.server) == world.session)
    }

    @Test func `the same agent run again joins the session while its owner has not marked it ended`() {
        var world = LeftRunning()
        let again = world.tree.add(702, at: 40, parent: world.server, .agent)

        #expect(world.resolve(again).actor == .session(world.session))
        #expect(!world.memory.hasEnded(world.session))
    }

    @Test func `a member left running that runs the agent in its place starts a session inside the ended one`() {
        var world = LeftRunning()
        world.memory.markEnded(world.session)
        world.tree.exec(world.server, .agent)

        let answer = world.resolve(world.server)

        #expect(answer.actor == Fixture.session(world.server))
        #expect(answer.enclosing == Fixture.inside(world.session))
        #expect(world.memory.session(of: world.server) == Fixture.root(world.server))
    }

    @Test func `the root of an ended session stays in it`() {
        var world = LeftRunning()
        world.memory.markEnded(world.session)

        let answer = world.resolve(world.agent)

        #expect(answer.actor == .session(world.session))
        #expect(answer.link == .itself)
    }

    @Test func `a tool started in what an ended session left running stays in that session`() {
        var world = LeftRunning()
        world.memory.markEnded(world.session)
        let tool = world.tree.add(702, at: 40, parent: world.server, .curl)

        #expect(world.resolve(tool).actor == .session(world.session))
    }

    @Test func `a process in no session that runs the agent under an ended session starts its own inside it`() {
        // The new process is first resolved after it ran the agent, so nothing was remembered for it: the join path.
        var world = LeftRunning()
        world.memory.markEnded(world.session)
        let child = world.tree.add(702, at: 40, parent: world.server, .zsh)
        world.tree.exec(child, .agent)

        let answer = world.resolve(child)

        #expect(answer.actor == Fixture.session(child))
        #expect(answer.enclosing == Fixture.inside(world.session))
    }

    @Test(arguments: [true, false])
    func `a member that ran the agent and has exited keeps the ended session; one still running leaves it`(
        hasExited: Bool
    ) {
        // Resolved again after the end, as after a resync: whatever an exited process ran in the session, it ran
        // before the end.
        var world = LeftRunning()
        let member = world.tree.add(702, at: 22, parent: world.agent, .agent)
        #expect(world.resolve(member).actor == .session(world.session))
        if hasExited {
            world.tree.markExited(member, at: 29)
        }
        world.memory.markEnded(world.session)

        let answer = world.resolve(member)

        #expect(answer.actor == (hasExited ? .session(world.session) : Fixture.session(member)))
        #expect(world.memory.session(of: member) == (hasExited ? world.session : Fixture.root(member)))
    }

    @Test func `the mark lasts while the memory keeps the session's chain, and goes with it`() {
        var world = LeftRunning()
        world.memory.markEnded(world.session)
        #expect(world.memory.hasEnded(world.session))
        // Marking a session the memory keeps no chain for changes nothing.
        let unknown = Fixture.root(Tree.key(900, at: 50))
        world.memory.markEnded(unknown)
        #expect(!world.memory.hasEnded(unknown))
        #expect(world.memory.chain(of: unknown) == nil)

        world.memory.forget(world.server)
        #expect(world.memory.hasEnded(world.session))
        world.memory.forget(world.agent)
        #expect(world.memory.chain(of: world.session) == nil)
        #expect(!world.memory.hasEnded(world.session))
    }
}
