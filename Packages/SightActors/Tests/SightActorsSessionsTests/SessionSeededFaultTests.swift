// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The shortest streams of two faults the seeded streams show past the seeds of a default run, each a known issue
/// until it is ruled on (M2-29). With any step after the opening left out, neither fails.
@Suite("Session engine: faults the seeded streams found")
struct SessionSeededFaultTests {
    /// Seed 308 of `SessionEngineResyncAgreementTests`.
    ///
    /// An agent's child of the same agent exits; the agent is seen again; then the agent and a shell exit at one
    /// moment, and a table that keeps one exited record lets go of the agent's before that moment is resolved. The
    /// engine that saw every event then ends the session at the child's exit, exactly, before the agent was last seen.
    /// The one that fell behind over the last moment gives the window from that sighting to the resync.
    @Test func `a root let go of at its own exit does not end its session at an earlier holder's exit`() throws {
        var world = EngineWorld()
        let root = world.start(700, .agent)
        let child = world.start(701, .agent, parent: root)
        let shell = world.start(702, .shell)
        world.tick()
        world.exit(child)
        world.tick()
        world.chdir(root, "/Users/example/dev/elsewhere")
        let sighted = world.time

        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var live = Engine.fixture(limits: limits)
        var applied = 0
        live.run(world, from: &applied)
        var given = live

        world.tick()
        world.exit(root)
        world.exit(shell)
        live.run(world, from: &applied)
        try SessionEngineResyncTests.resync(&given, &world, since: sighted, restating: [])

        #expect(given.session(root)?.end == AgentSession.End(
            lastSeen: sighted, foundGone: world.time, isExact: false, isInsideGap: true
        ))
        withKnownIssue("An exit let go of at the exited limit in its own moment is lost to the session it held open.") {
            #expect(SessionEngineResyncAgreementTests.disagreement(given, live) == nil)
        }
    }

    /// Seed 715 of `SessionSeamPropertyTests`.
    ///
    /// An agent runs a shell in its place, and its child of the same agent stays in its session by the memory alone. A
    /// memory of one process drops the child for a bot. Another agent under the child then opens a session whose walk
    /// names the child as the root of a session of its own, which starts at the next moment, when the child is seen
    /// again. The first is told when that moment begins and the second when it settles, both with its time.
    @Test func `the audit finds no breach where an outer session starts one moment after one inside it`() {
        var limits = SessionEngineLimits()
        limits.memoryCapacity = 1
        var driver = SeamDriver(limits: limits)
        driver.subscribe(0)
        let launcher = driver.world.start(700, .agent)
        let child = driver.world.start(701, .agent, parent: launcher)
        driver.world.tick()
        driver.world.exec(launcher, .shell)
        driver.world.tick()
        driver.world.start(702, .bot)
        driver.world.tick()
        driver.world.start(703, .otherAgent, parent: child)
        driver.world.tick()
        driver.world.chdir(child, "/Users/example/dev/elsewhere")
        driver.run()

        let told = SeamDriver.shape(driver.read(0))
        #expect(told == ["marker", "opened 700", "opened 702", "opened 703", "changed 700", "opened 701"])
        #expect(driver.seam.engine.eventsAfterSettle == 0)
        withKnownIssue("The audit takes two steps of the seam that carry one time for one step.") {
            #expect(driver.violations(0).isEmpty)
        }
    }
}
