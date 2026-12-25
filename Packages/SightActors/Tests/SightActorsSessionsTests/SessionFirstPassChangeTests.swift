// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What a snapshot says of the first pass after a new registry file or an answer of the person's: not that it is over,
/// until the change has settled and an agent known only by it is in the snapshot. So a page that would say that no
/// agent runs has one thing to ask, and no time to wait by itself.
@Suite("Session seam: the first pass and a change of what is known as an agent")
struct SessionFirstPassChangeTests {
    /// A file that knows the process of `none()` as an agent's.
    private static let knowing = EngineRegistry.matcher(sequence: 2)

    /// A seam that says that the first pass is over and has no session, over a process that the file in use does not
    /// know as an agent's.
    private static func none() -> (SeamDriver, ProcessKey) {
        var driver = SeamDriver()
        driver.seam.replaceRecognizer(EngineRegistry.matcher(agent: false))
        let process = driver.world.start(700, .agent)
        driver.run()
        driver.send(.firstPassEnded(driver.world.time))
        driver.seam.settle()
        #expect(driver.isOver && driver.roots.isEmpty)
        return (driver, process)
    }

    @Test(arguments: SessionFirstPassTests.Settling.allCases)
    func `after a change inside a moment it is said again once that moment is settled, with the agent`(
        settling: SessionFirstPassTests.Settling
    ) {
        var (driver, process) = Self.none()
        driver.world.tick()
        driver.world.start(800, .shell)
        driver.run(settling: false)
        #expect(driver.isOver)

        driver.seam.replaceRecognizer(Self.knowing)
        #expect(!driver.isOver && driver.roots.isEmpty)
        #expect(driver.seam.attribution(of: process) == .notYetResolved)
        settling.settle(&driver)
        #expect(driver.isOver && driver.roots == [process])
    }

    /// The change is worked out with the news of the next moment, so it has settled when that one has.
    @Test(arguments: SessionFirstPassTests.Settling.allCases)
    func `after a change between two moments the next one only begins what settles it`(
        settling: SessionFirstPassTests.Settling
    ) {
        var (driver, process) = Self.none()
        driver.seam.replaceRecognizer(Self.knowing)
        #expect(!driver.isOver && driver.roots.isEmpty)
        settling.settle(&driver)
        if settling == .theNextMoment {
            #expect(!driver.isOver && driver.roots.isEmpty)
            driver.seam.settle()
        }
        #expect(driver.isOver && driver.roots == [process])
    }

    @Test func `it is taken back once however many changes wait, and readers are given the agent alone`() {
        var (driver, _) = Self.none()
        driver.subscribe(1)
        _ = driver.read(1)
        let changes = driver.seam.snapshot().changeCount
        for sequence in [2, 3] {
            driver.seam.replaceRecognizer(EngineRegistry.matcher(sequence: sequence))
            #expect(!driver.isOver)
            #expect(driver.seam.snapshot().changeCount == changes + 1)
        }
        #expect(driver.read(1).isEmpty)
        driver.seam.settle()
        // The session, and that it is over again.
        #expect(driver.isOver && driver.seam.snapshot().changeCount == changes + 3)
        #expect(SeamDriver.shape(driver.read(1)) == ["opened 700"])
    }

    @Test func `a file that says the same takes nothing back`() {
        var (driver, _) = Self.none()
        let before = driver.seam.snapshot()
        driver.seam.replaceRecognizer(EngineRegistry.matcher(agent: false))
        #expect(driver.seam.snapshot() == before)
    }

    @Test func `inside the provider's resync it is taken back at once, and said again at the marker`() {
        var (driver, process) = Self.none()
        let from = driver.world.time
        driver.world.tick()
        let gap = ObservationGap(from: from, to: driver.world.time, reason: .subscriberFellBehind)
        gap.map { driver.send(.gap($0)) }
        #expect(driver.seam.isInRun && driver.isOver)

        driver.seam.replaceRecognizer(Self.knowing)
        #expect(!driver.isOver)
        // A settle does nothing inside a run.
        driver.seam.settle()
        #expect(!driver.isOver)
        for record in driver.world.records.values where record.exit == nil {
            driver.send(.appeared(record))
        }
        #expect(!driver.isOver && driver.roots.isEmpty)
        driver.send(.resynchronized)
        #expect(driver.isOver && driver.roots == [process])
    }

    @Test func `a change that settles says nothing the stream has not told`() {
        var driver = SeamDriver()
        driver.world.start(700, .agent.unread)
        driver.run()
        driver.seam.replaceRecognizer(Self.knowing)
        driver.seam.settle()
        #expect(!driver.isOver)
        // Told, and a change before that moment is settled: one settle is of both.
        driver.world.tick()
        driver.send(.firstPassEnded(driver.world.time))
        driver.seam.replaceRecognizer(EngineRegistry.matcher(sequence: 3))
        #expect(!driver.isOver)
        driver.seam.settle()
        #expect(driver.isOver)
    }

    @Test func `after an answer of the person's the service says it again once the stream went quiet`() async throws {
        var harness = await AnsweredHarness()
        let service = harness.sessions.service
        let root = harness.world.start(700, .helper)
        await harness.settle([.resynchronized, .firstPassEnded(harness.world.time)])
        let none = await service.snapshot()
        #expect(none.firstPassEnded && none.sessions.isEmpty)

        try await harness.sessions.keep(.agent, for: ToldFixture.helper)
        let waiting = await service.snapshot()
        #expect(!waiting.firstPassEnded && waiting.sessions.isEmpty)
        await harness.quiet()
        let settled = await service.snapshot()
        #expect(settled.firstPassEnded && settled.sessions.map(\.root.process) == [root])

        // Another kind of the same program changes nothing of what is known as an agent.
        try await harness.sessions.keep(.bot, for: ToldFixture.helper)
        #expect(await service.snapshot() == settled)
        await service.stop()
    }
}

private extension SeamDriver {
    /// The root processes of the sessions the seam's snapshot holds.
    var roots: [ProcessKey] {
        seam.snapshot().sessions.map(\.root.process)
    }
}
