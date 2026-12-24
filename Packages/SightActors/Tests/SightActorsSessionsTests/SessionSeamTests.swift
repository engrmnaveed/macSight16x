// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What the seam tells its readers, one rule a test (`SessionSource`). Every reader's stream is audited as it reads.
@Suite("Session seam")
struct SessionSeamTests {
    @Test func `a session is opened, changed when a fact changes, and ended once, as the engine has it`() {
        var driver = SeamDriver()
        driver.subscribe(1)
        let root = driver.world.start(700, .agent)
        driver.run()
        #expect(SeamDriver.shape(driver.read(1)) == ["marker", "opened 700"])
        driver.world.tick()
        let tool = driver.world.start(701, .curl, parent: root)
        driver.run()
        let changed = driver.read(1)
        #expect(SeamDriver.shape(changed) == ["changed 700"])
        #expect(changed.first?.session == driver.session(root))
        driver.world.tick()
        driver.world.exit(tool)
        driver.world.exit(root)
        driver.run()
        let ended = driver.read(1)
        #expect(SeamDriver.shape(ended) == ["ended 700"])
        #expect(ended.first?.session == driver.session(root))
        #expect(ended.first?.session?.end == driver.session(root)?.end)
        #expect(driver.violations(1).isEmpty)
    }

    @Test func `nothing is sent when only time moves`() {
        var driver = SeamDriver()
        driver.subscribe(1)
        driver.world.start(700, .agent)
        let busy = driver.world.start(710, .agent)
        driver.run()
        _ = driver.read(1)
        let before = driver.seam.snapshot().changeCount
        driver.seam.settle()
        driver.world.tick(600)
        // A process in no session, at a later moment: the sessions' facts are the same.
        driver.world.start(800, .shell)
        driver.run()
        #expect(driver.read(1).isEmpty)
        #expect(driver.seam.snapshot().changeCount == before)
        // One session changes: the other, whose facts are the same, gets nothing.
        driver.world.tick()
        driver.world.start(711, .curl, parent: busy)
        driver.run()
        #expect(SeamDriver.shape(driver.read(1)) == ["changed 710"])
        #expect(driver.violations(1).isEmpty)
    }

    /// On a Mac where no agent runs the seam reports nothing, for as long as Sight runs. That it looked all the same is
    /// what lets a page say that there is none.
    @Test func `how far the sessions were looked for goes on while none changes, and with none at all`() {
        var world = EngineWorld()
        let shell = world.start(800, .shell)
        var seam = SessionSeam(engine: Engine.fixture(opened: false))
        world.events.forEach { seam.apply($0) }
        seam.settle()
        #expect(seam.snapshot().observedThrough == nil, "the opening is not read yet")
        seam.apply(.resynchronized)
        seam.settle()
        #expect(seam.snapshot().observedThrough == world.time)
        world.tick(600)
        world.exit(shell)
        seam.apply(world.events[1])
        seam.settle()
        #expect(seam.snapshot().observedThrough == world.time)
        #expect(seam.snapshot().sessions.isEmpty && seam.snapshot().latest == nil)
        #expect(seam.snapshot().changeCount == 0)
    }

    @Test func `an ended session gets nothing more while what it left runs on, and the snapshot shows it as it is`() {
        var driver = SeamDriver()
        driver.subscribe(1)
        let root = driver.world.start(700, .agent)
        let server = driver.world.start(701, .node, parent: root)
        driver.run()
        driver.world.tick()
        driver.world.exit(root)
        driver.run()
        #expect(SeamDriver.shape(driver.read(1)) == ["marker", "opened 700", "ended 700"])
        driver.world.tick()
        driver.world.exit(server)
        driver.run()
        #expect(driver.read(1).isEmpty)
        #expect(driver.seam.snapshot().sessions.first?.life == .ended(stillRunning: 0))
        #expect(driver.violations(1).isEmpty)
    }

    @Test func `a late reader gets every session kept now, ended ones too, and no history`() {
        var driver = SeamDriver()
        driver.subscribe(1)
        let over = driver.world.start(700, .agent)
        let going = driver.world.start(710, .agent)
        driver.run()
        driver.world.tick()
        driver.world.exit(over)
        driver.world.start(711, .curl, parent: going)
        driver.run()
        _ = driver.read(1)
        driver.subscribe(2)
        let opening = driver.read(2)
        #expect(SeamDriver.shape(opening) == ["opened 700 over", "opened 710", "marker"])
        #expect(opening.compactMap(\.session) == [driver.session(over), driver.session(going)])
        #expect(driver.violations(2).isEmpty)
    }

    @Test func `the opening lists an outer session before the session inside it, whatever their keys`() {
        var driver = SeamDriver()
        // The root runs the other agent, then this agent in its place: the inner session's key sorts first.
        let root = driver.world.start(700, .otherAgent)
        driver.run()
        driver.world.tick()
        driver.world.exec(root, .agent)
        driver.run()
        driver.subscribe(1)
        let opening = driver.read(1)
        #expect(opening.compactMap(\.session?.root.agent) == [EngineRegistry.otherAgent, EngineRegistry.agent])
        #expect(opening.compactMap(\.session).last?.bounds == [engineRoot(root, EngineRegistry.otherAgent)])
        #expect(driver.violations(1).isEmpty)
    }

    @Test func `a gap of the provider reaches the readers as it came, then what it changed`() throws {
        var driver = SeamDriver()
        driver.subscribe(1)
        let root = driver.world.start(700, .agent)
        driver.run()
        _ = driver.read(1)
        let from = driver.world.time
        driver.world.tick(30)
        let gap = try #require(ObservationGap(from: from, to: driver.world.time, reason: .sourceFailed))
        driver.send(.gap(gap))
        let events = driver.read(1)
        #expect(events.first == .gap(gap))
        #expect(SeamDriver.shape(events) == ["gap sourceFailed", "changed 700"])
        #expect(events.last?.session?.gaps == AgentSession.Gaps(count: 1, latest: gap))
        #expect(events.last?.moment == gap.to)
        #expect(driver.session(root)?.life.isEnded == false)
        #expect(driver.violations(1).isEmpty)
    }

    @Test func `a provider's resync reaches readers as its gap from the last moment told, then a resync`() throws {
        var driver = SeamDriver()
        driver.subscribe(1)
        driver.subscribe(2)
        let left = driver.world.start(700, .agent)
        let stays = driver.world.start(710, .agent)
        driver.run()
        let told = driver.world.time
        driver.world.tick()
        // Something the seam does not publish: a process in no session, at a later moment.
        driver.world.start(800, .shell)
        driver.run()
        let given = driver.world.time
        driver.world.tick(5)
        let gap = try #require(ObservationGap(from: given, to: driver.world.time, reason: .subscriberFellBehind))
        driver.send(.gap(gap))
        // The resync restates what runs and leaves out the root that exited inside the gap.
        for key in [stays, driver.world.records.keys.first { $0.pid == 800 }].compactMap(\.self) {
            if var record = driver.world.records[key] {
                record.lastSeen = driver.world.time
                driver.send(.appeared(record))
            }
        }
        driver.send(.resynchronized)
        for id: UInt64 in [1, 2] {
            let events = driver.read(id)
            #expect(SeamDriver.shape(events).suffix(4) == [
                "gap subscriberFellBehind",
                "ended 700",
                "opened 710",
                "marker",
            ])
            let passed = events.compactMap { event -> ObservationGap? in
                if case let .gap(gap) = event {
                    gap
                } else {
                    nil
                }
            }
            #expect(passed.map(\.from) == [told])
            #expect(passed.map(\.to) == [gap.to])
            #expect(driver.violations(id).isEmpty)
        }
        #expect(driver.session(left)?.end?.isInsideGap == true)
    }

    @Test func `a session the engine let go of before its end was told reaches the readers as a resync without it`() {
        var limits = SessionEngineLimits()
        limits.endedSessionLimit = 0
        var driver = SeamDriver(limits: limits)
        driver.subscribe(1)
        let root = driver.world.start(700, .agent)
        driver.world.start(710, .agent)
        driver.run()
        _ = driver.read(1)
        driver.world.tick()
        driver.world.exit(root)
        driver.run()
        let events = driver.read(1)
        #expect(SeamDriver.shape(events) == ["gap subscriberFellBehind", "opened 710", "marker"])
        #expect(driver.seam.snapshot().counts.endsNotReported == 1)
        #expect(driver.session(root) == nil)
        #expect(driver.violations(1).isEmpty)
        #expect(driver.audits[1]?.goingOn.keys.contains(engineRoot(root)) == false)
    }

    @Test func `attribution: a process not yet seen says so, one not yet worked out says so, never a guess`() {
        var limits = SessionEngineLimits()
        limits.keptAfterExit = .seconds(1)
        var driver = SeamDriver(limits: limits)
        let unknown = SessionFixture.key(999)
        #expect(driver.seam.attribution(of: unknown) == .notYetSeen)
        let root = driver.world.start(700, .agent)
        driver.run(settling: false)
        #expect(driver.seam.attribution(of: root) == .notYetResolved)
        driver.seam.settle()
        guard case let .answered(answer) = driver.seam.attribution(of: root) else {
            Issue.record("A process the engine resolved has an answer.")
            return
        }
        #expect(answer.attribution.session == engineRoot(root))
        driver.world.tick()
        driver.world.exit(root)
        driver.run()
        driver.world.tick(5)
        driver.world.start(800, .shell)
        driver.run()
        #expect(driver.seam.attribution(of: root) == .notYetSeen)
    }
}
