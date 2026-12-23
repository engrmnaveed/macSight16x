// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The shortest streams of two faults the seeded streams showed past the seeds of a default run (M2-29): one of the
/// engine, and one of the rule the seam's stream was held to. With any step after the opening left out, neither showed.
@Suite("Session engine: faults the seeded streams found")
struct SessionSeededFaultTests {
    /// Seed 308 of `SessionEngineResyncAgreementTests`, with a table that keeps one exited record.
    @Test func `a root let go of at its own exit does not end its session at an earlier holder's exit`() throws {
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        try Self.checkRootLetGo(limits: limits, others: 1)
    }

    /// The same at the limits the app runs with: as many shells as the table keeps exited records exit with the root.
    @Test func `the same at the app's own limits`() throws {
        try Self.checkRootLetGo(limits: SessionEngineLimits(), others: ProcessTableState.defaultExitedLimit)
    }

    /// An agent's child of the same agent exits; the agent is seen again; then the agent and `others` shells exit at
    /// one moment, and the table lets go of the agent's exit before that moment is resolved. The engine that saw every
    /// event must end the session at the agent's exit, never at the child's. The one that fell behind over the last
    /// moment gives the window from the agent's last sighting to the resync.
    static func checkRootLetGo(limits: SessionEngineLimits, others: Int) throws {
        var world = EngineWorld()
        let root = world.start(700, .agent)
        let child = world.start(701, .agent, parent: root)
        let shells = (0 ..< others).map { world.start(Int32(702 + $0), .shell) }
        world.tick()
        world.exit(child)
        world.tick()
        world.chdir(root, "/Users/example/dev/elsewhere")
        let sighted = world.time

        var live = Engine.fixture(limits: limits)
        var applied = 0
        live.run(world, from: &applied)
        var given = live

        world.tick()
        world.exit(root)
        shells.forEach { world.exit($0) }
        live.run(world, from: &applied)
        try SessionEngineResyncTests.resync(&given, &world, since: sighted, restating: [])

        #expect(live.table.process(root) == nil)
        #expect(live.session(root)?.end == AgentSession.End(
            lastSeen: world.time, foundGone: world.time, isExact: true
        ))
        #expect(given.session(root)?.end == AgentSession.End(
            lastSeen: sighted, foundGone: world.time, isExact: false, isInsideGap: true
        ))
        #expect(SessionEngineResyncAgreementTests.disagreement(given, live) == nil)
    }

    /// Seed 715 of `SessionSeamPropertyTests`.
    ///
    /// An agent runs a shell in its place, and its child of the same agent stays in its session by the memory alone. A
    /// memory of one process drops the child for a bot. Another agent under the child then opens a session whose walk
    /// names the child as the root of a session of its own, which starts at the next moment, when the child is seen
    /// again. The first is told when that moment begins and the second when it settles, both with its time: "Every
    /// session event carries the latest moment the engine had" (architecture §16.10). The audit once took one time for
    /// one step, in which an outer session does come first.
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
        #expect(driver.violations(0).isEmpty)
    }
}
