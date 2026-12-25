// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// When a snapshot says that the first pass over the signatures is over (`SessionSnapshot.firstPassEnded`): once the
/// moment the stream told it at is settled, and never before every agent known by then is in the snapshot.
@Suite("Session seam: the first pass over the signatures")
struct SessionFirstPassTests {
    /// What settles the moment it was told at.
    enum Settling: CaseIterable {
        case quiet
        case theNextMoment
        case aGap

        func settle(_ driver: inout SeamDriver) {
            let told = driver.world.time
            driver.world.tick()
            switch self {
            case .quiet: driver.seam.settle()
            case .theNextMoment:
                driver.world.start(900, .shell)
                driver.run(settling: false)
            case .aGap:
                let gap = ObservationGap(from: told, to: driver.world.time, reason: .fellBehind)
                gap.map { driver.send(.gap($0)) }
            }
        }
    }

    /// A seam that knows of one process, whose signature is not read yet.
    private static func unread() -> (SeamDriver, ProcessKey) {
        var driver = SeamDriver()
        let process = driver.world.start(700, .agent.unread)
        driver.run()
        return (driver, process)
    }

    @Test(arguments: Settling.allCases)
    func `a snapshot says it with the agent the last signature gives, never before`(settling: Settling) {
        var (driver, process) = Self.unread()
        #expect(!driver.isOver && driver.seam.snapshot().sessions.isEmpty)
        driver.world.tick()
        driver.world.exec(process, .agent)
        driver.run(settling: false)
        driver.send(.firstPassEnded(driver.world.time))
        // The agent of this look is not worked out yet, so "none" would be wrong.
        #expect(!driver.isOver && driver.seam.snapshot().sessions.isEmpty)
        settling.settle(&driver)
        #expect(driver.isOver && driver.seam.snapshot().sessions.map(\.root.process) == [process])
        #expect(driver.seam.snapshot().counts.eventsAfterSettle == 0)
    }

    @Test(arguments: Settling.allCases)
    func `told by a look with nothing else, or right after the opening, it is said the same way`(settling: Settling) {
        for lookedAgain in [false, true] {
            var driver = SeamDriver()
            if lookedAgain {
                driver.world.start(700, .shell)
                driver.run(settling: false)
                driver.world.tick()
            }
            driver.send(.firstPassEnded(driver.world.time))
            #expect(!driver.isOver)
            #expect(driver.seam.snapshot().observedThrough == driver.world.time)
            settling.settle(&driver)
            #expect(driver.isOver)
        }
    }

    @Test func `it is no news of a moment already settled, and until it is told no settle says it`() {
        var (driver, _) = Self.unread()
        driver.seam.settle()
        #expect(!driver.isOver)
        driver.send(.firstPassEnded(driver.world.time))
        driver.seam.settle()
        #expect(driver.isOver)
        #expect(driver.seam.snapshot().counts.eventsAfterSettle == 0)
    }

    @Test func `the snapshot counts it as one change, and readers are given nothing`() {
        var (driver, _) = Self.unread()
        driver.subscribe(1)
        _ = driver.read(1)
        let changes = driver.seam.snapshot().changeCount
        driver.world.tick()
        driver.send(.firstPassEnded(driver.world.time))
        #expect(driver.seam.snapshot().changeCount == changes)
        driver.seam.settle()
        #expect(driver.seam.snapshot().changeCount == changes + 1)
        driver.seam.settle()
        #expect(driver.seam.snapshot().changeCount == changes + 1)
        #expect(driver.read(1).isEmpty)
    }

    /// A resync of the provider, with something after its marker or not.
    private static func resync(_ driver: inout SeamDriver, telling inside: Bool = false, thenTelling after: Bool) {
        let from = driver.world.time
        driver.world.tick()
        let gap = ObservationGap(from: from, to: driver.world.time, reason: .subscriberFellBehind)
        gap.map { driver.send(.gap($0)) }
        let told = driver.isOver
        for record in driver.world.records.values where record.exit == nil {
            driver.send(.appeared(record))
        }
        if inside {
            driver.send(.firstPassEnded(driver.world.time))
        }
        #expect(driver.isOver == told)
        driver.send(.resynchronized)
        #expect(driver.isOver == told)
        if after {
            driver.send(.firstPassEnded(driver.world.time))
        }
        #expect(driver.isOver == told)
        driver.seam.settle()
    }

    @Test func `the provider's resync takes nothing back, and may tell it for the first time`() {
        var (driver, _) = Self.unread()
        // One inside the resync is against the contract, and says nothing.
        Self.resync(&driver, telling: true, thenTelling: false)
        #expect(!driver.isOver)
        Self.resync(&driver, thenTelling: true)
        #expect(driver.isOver)
        let changes = driver.seam.snapshot().changeCount
        Self.resync(&driver, thenTelling: true)
        #expect(driver.isOver)
        // The resync itself is one change; that it is over is none.
        #expect(driver.seam.snapshot().changeCount == changes + 1)
    }

    /// With exact times, and looking at intervals; told and settled before the stream ended, or only told.
    @Test(arguments: [false, true], [false, true])
    func `after a second opening only the new stream can say it`(startsAreExact: Bool, wasSettled: Bool) {
        var driver = SeamDriver()
        driver.seam = SessionSeam(engine: Engine.fixture(startsAreExact: startsAreExact))
        driver.world.start(700, .agent)
        driver.send(.resynchronized)
        driver.run()
        driver.world.tick()
        driver.send(.firstPassEnded(driver.world.time))
        if wasSettled {
            driver.seam.settle()
        }
        #expect(driver.isOver == wasSettled)
        let changes = driver.seam.snapshot().changeCount
        driver.seam.beginOpening(after: .sourceFailed)
        #expect(!driver.isOver)
        #expect(driver.seam.snapshot().changeCount > changes)

        driver.world.tick()
        for record in driver.world.records.values {
            driver.send(.appeared(record))
        }
        driver.send(.resynchronized)
        driver.seam.settle()
        #expect(!driver.isOver)
        driver.send(.firstPassEnded(driver.world.time))
        // A stream with exact times has shown by this event that observing had resumed.
        #expect(!driver.seam.isInRun && driver.seam.snapshot().notObservedSince == nil)
        #expect(!driver.isOver)
        driver.seam.settle()
        #expect(driver.isOver)
        #expect(driver.seam.snapshot().sessions.map(\.root.process.pid) == [700])
        #expect(driver.seam.snapshot().counts.eventsAfterSettle == 0)
    }

    @Test func `a seam that starts over has not been told`() {
        var (driver, _) = Self.unread()
        driver.send(.firstPassEnded(driver.world.time))
        driver.seam.settle()
        #expect(driver.isOver)
        driver.seam.startOver(with: EngineRegistry.matcher(), at: EngineWorld.began)
        #expect(!driver.isOver)
        driver.send(.resynchronized)
        driver.seam.settle()
        #expect(!driver.isOver)
    }

    /// What `SessionSnapshot.firstPassEnded` warns a page of.
    @Test func `it stays said after a change of file, and an agent only the new file knows comes once that settles`() {
        var driver = SeamDriver()
        driver.seam.replaceRecognizer(EngineRegistry.matcher(agent: false))
        driver.subscribe(1)
        let process = driver.world.start(700, .agent)
        driver.run()
        driver.send(.firstPassEnded(driver.world.time))
        driver.seam.settle()
        _ = driver.read(1)
        #expect(driver.isOver && driver.seam.snapshot().sessions.isEmpty)
        let before = driver.seam.snapshot()

        driver.seam.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        #expect(driver.seam.snapshot() == before)
        #expect(driver.seam.attribution(of: process) == .notYetResolved)
        driver.seam.settle()
        #expect(driver.isOver && driver.seam.snapshot().sessions.map(\.root.process) == [process])
        #expect(SeamDriver.shape(driver.read(1)) == ["opened 700"])
    }

    @Test func `a snapshot of nothing does not say it`() {
        #expect(!SessionSnapshot.empty.firstPassEnded)
    }
}

private extension SeamDriver {
    /// Whether the seam's snapshot says that the first pass is over.
    var isOver: Bool {
        seam.snapshot().firstPassEnded
    }
}
