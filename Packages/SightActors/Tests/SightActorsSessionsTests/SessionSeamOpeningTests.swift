// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// A second opening, when the owner subscribes to the provider again (`SessionSeam.beginOpening(after:)`): what the
/// readers are told.
@Suite("Session seam: a second opening")
struct SessionSeamOpeningTests {
    @Test func `a second opening reaches the readers as a gap with the owner's reason, then what changed`() {
        var driver = SeamDriver()
        driver.subscribe(1)
        let left = driver.world.start(700, .agent)
        let stays = driver.world.start(710, .agent)
        driver.run()
        _ = driver.read(1)
        let told = driver.world.time
        driver.seam.beginOpening(after: .sourceFailed)
        driver.world.tick(10)
        // The new stream's opening: only what runs now.
        if var record = driver.world.records[stays] {
            record.lastSeen = driver.world.time
            driver.send(.appeared(record))
        }
        driver.send(.resynchronized)
        // A provider with exact times: observing is known to have resumed only at the new stream's first event after
        // the marker. Until the engine says so, nothing reaches the readers.
        #expect(driver.seam.isInRun)
        #expect(driver.read(1).isEmpty)
        driver.world.tick()
        driver.world.start(720, .shell)
        driver.run(settling: false)
        let events = driver.read(1)
        #expect(SeamDriver.shape(events) == ["gap sourceFailed", "ended 700", "changed 710"])
        if case let .gap(gap) = events.first {
            #expect(gap.from == told)
            #expect(gap.to == driver.world.time)
        }
        #expect(driver.session(left)?.end?.isInsideGap == true)
        #expect(driver.seam.snapshot().counts.resubscriptions == 1)
        #expect(driver.violations(1).isEmpty)
    }

    @Test func `the event that ends a second opening is news of its own moment, as for the focus`() {
        var driver = SeamDriver()
        driver.world.start(710, .agent)
        driver.run()
        driver.seam.beginOpening(after: .sourceFailed)
        driver.world.tick(10)
        driver.send(.resynchronized)
        driver.world.tick()
        let agent = driver.world.start(720, .agent)
        driver.run()
        #expect(!driver.seam.isInRun)
        #expect(driver.seam.attention.focus.contains(agent))
        #expect(driver.session(agent) != nil)
    }

    @Test func `a stream that ends inside a provider's resync: the second opening's gap covers it`() throws {
        var driver = SeamDriver()
        driver.subscribe(1)
        let left = driver.world.start(700, .agent)
        let stays = driver.world.start(710, .agent)
        driver.run()
        _ = driver.read(1)
        let told = driver.world.time
        driver.world.tick(3)
        let gap = try #require(ObservationGap(from: told, to: driver.world.time, reason: .subscriberFellBehind))
        driver.send(.gap(gap))
        if var record = driver.world.records[stays] {
            record.lastSeen = driver.world.time
            driver.send(.appeared(record))
        }
        // The stream ends before the resync's marker: nothing of it reached the readers.
        #expect(driver.seam.isInRun)
        #expect(driver.read(1).isEmpty)
        driver.seam.beginOpening(after: .sourceFailed)
        driver.world.tick(10)
        if var record = driver.world.records[stays] {
            record.lastSeen = driver.world.time
            driver.send(.appeared(record))
        }
        driver.send(.resynchronized)
        driver.world.tick()
        driver.world.start(720, .shell)
        driver.run(settling: false)
        let events = driver.read(1)
        #expect(SeamDriver.shape(events).first == "gap sourceFailed")
        if case let .gap(covering) = events.first {
            #expect(covering.from == told)
            #expect(covering.to == driver.world.time)
        }
        #expect(events.contains { $0.session?.root == engineRoot(left) && $0.session?.life.isEnded == true })
        #expect(!driver.seam.isInRun)
        #expect(driver.violations(1).isEmpty)
    }
}
