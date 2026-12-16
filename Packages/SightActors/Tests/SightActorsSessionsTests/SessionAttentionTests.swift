// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The attention the seam asks of the process provider: the agent processes of the sessions going on, with whether a
/// screen is watching, and nothing else.
@Suite("Session attention", .timeLimit(.minutes(1)))
struct SessionAttentionTests {
    @Test func `the focus is the agent processes of the sessions going on, with whether a screen watches`() {
        var driver = SeamDriver()
        #expect(driver.seam.attention == .background)
        let first = driver.world.start(700, .agent)
        let shell = driver.world.start(701, .shell, parent: first)
        let second = driver.world.start(710, .otherAgent)
        driver.run()
        #expect(driver.seam.attention == Attention(isWatched: false, focus: [first, second]))
        #expect(!driver.seam.attention.focus.contains(shell))
        driver.seam.isWatched = true
        #expect(driver.seam.attention == Attention(isWatched: true, focus: [first, second]))
    }

    @Test func `when the root exits, the processes of its agent that hold the session open are the focus`() {
        var driver = SeamDriver()
        let launcher = driver.world.start(700, .agent)
        let agent = driver.world.start(701, .agent, parent: launcher)
        driver.world.start(702, .curl, parent: agent)
        driver.run()
        #expect(driver.seam.attention.focus == [launcher, agent])
        driver.world.tick()
        driver.world.exit(launcher)
        driver.run()
        #expect(driver.session(launcher)?.life == .running(heldOpenBy: .otherProcessesOfTheAgent))
        #expect(driver.seam.attention.focus == [agent])
    }

    @Test func `the focus is cleared when a session ends, and only that session's`() {
        var driver = SeamDriver()
        let ending = driver.world.start(700, .agent)
        driver.world.start(701, .node, parent: ending)
        let going = driver.world.start(710, .agent)
        driver.run()
        driver.world.tick()
        driver.world.exit(ending)
        driver.run()
        #expect(driver.session(ending)?.life == .ended(stillRunning: 1))
        #expect(driver.seam.attention.focus == [going])
        driver.world.tick()
        driver.world.exit(going)
        driver.run()
        #expect(driver.seam.attention.focus.isEmpty)
    }

    @Test func `a session that has ended leaves the focus even while a process of its agent still runs`() {
        // The engine puts no running agent process in an ended session unless its memory let go of the session's
        // mark; the focus does not rest on that.
        var driver = SeamDriver()
        let root = driver.world.start(700, .agent)
        driver.run()
        var sessions = driver.seam.engine.sessions
        sessions[engineRoot(root)]?.life = .ended(stillRunning: 0)
        #expect(driver.seam.focus.focus(in: driver.seam.engine.sessions) == [root])
        #expect(driver.seam.focus.focus(in: sessions).isEmpty)
    }

    @Test func `a process a new registry file recognizes as an agent's root joins the focus once it is resolved`() {
        var driver = SeamDriver()
        driver.seam.replaceRecognizer(EngineRegistry.matcher(sequence: 1, other: false))
        let other = driver.world.start(710, .otherAgent)
        driver.run()
        #expect(driver.seam.attention.focus.isEmpty)
        driver.seam.replaceRecognizer(EngineRegistry.matcher(sequence: 2, other: true))
        driver.seam.settle()
        #expect(driver.seam.attention.focus == [other])
    }

    @Test func `the attention names process keys only: no path, no folder, no name`() throws {
        var driver = SeamDriver()
        let root = driver.world.start(700, .agent, cwd: "/Users/example/dev/acme-api")
        driver.run()
        driver.seam.isWatched = true
        let data = try JSONEncoder().encode(driver.seam.attention)
        let text = try #require(String(data: data, encoding: .utf8))
        for observed in ["/opt/example", "example-agent", "acme-api", "/Users", "EXAMPLETM1"] {
            #expect(!text.contains(observed))
        }
        #expect(driver.seam.attention.focus == [root])
        let fields = Mirror(reflecting: driver.seam.attention).children.compactMap(\.label)
        #expect(fields.sorted() == ["focus", "isWatched"])
    }
}
