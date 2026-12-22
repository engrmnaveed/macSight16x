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
    @Test func `readers are told at once that observing stopped, then a gap from that moment once it resumes`() {
        var driver = SeamDriver()
        driver.subscribe(1)
        let left = driver.world.start(700, .agent)
        let stays = driver.world.start(710, .agent)
        driver.run()
        _ = driver.read(1)
        let told = driver.world.time
        driver.seam.beginOpening(after: .sourceFailed)
        #expect(driver.read(1) == [.notObserving(since: told)])
        #expect(driver.seam.snapshot().notObservedSince == told)
        driver.world.tick(10)
        // The new stream's opening: only what runs now.
        if var record = driver.world.records[stays] {
            record.lastSeen = driver.world.time
            driver.send(.appeared(record))
        }
        driver.send(.resynchronized)
        // A provider with exact times: observing is known to have resumed only at the new stream's first event after
        // the marker. Until the engine says so, nothing more reaches the readers, and they know why.
        driver.seam.settle()
        driver.seam.settle()
        #expect(driver.seam.isInRun)
        #expect(driver.read(1).isEmpty)
        #expect(driver.seam.snapshot().notObservedSince == told)
        driver.world.tick()
        driver.world.start(720, .shell)
        driver.run(settling: false)
        let events = driver.read(1)
        #expect(SeamDriver.shape(events) == ["gap sourceFailed", "ended 700", "changed 710"])
        if case let .gap(gap) = events.first {
            #expect(gap.from == told)
            #expect(gap.to == driver.world.time)
        }
        #expect(driver.seam.snapshot().notObservedSince == nil)
        #expect(driver.session(left)?.end?.isInsideGap == true)
        #expect(driver.seam.snapshot().counts.resubscriptions == 1)
        #expect(driver.violations(1).isEmpty)
    }

    @Test func `a source that fails again and again is told once, and a reader that joins meanwhile is told too`() {
        var driver = SeamDriver()
        driver.subscribe(1)
        driver.world.start(700, .agent)
        driver.run()
        _ = driver.read(1)
        let told = driver.world.time
        for _ in 0 ..< 5 {
            driver.seam.beginOpening(after: .sourceFailed)
        }
        #expect(driver.read(1) == [.notObserving(since: told)])
        #expect(driver.seam.snapshot().counts.resubscriptions == 5)
        driver.subscribe(2)
        #expect(SeamDriver.shape(driver.read(2)) == ["opened 700", "marker", "not observing"])
        #expect(driver.violations(1).isEmpty)
        #expect(driver.violations(2).isEmpty)
    }

    @Test func `an end the seam could not report after a second opening gets a gap from the last moment observed`() {
        var limits = SessionEngineLimits()
        limits.endedSessionLimit = 0
        var driver = SeamDriver(limits: limits)
        driver.subscribe(1)
        driver.world.start(700, .agent)
        let stays = driver.world.start(710, .agent)
        driver.run()
        _ = driver.read(1)
        let told = driver.world.time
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
        #expect(SeamDriver.shape(events) == ["not observing", "gap subscriberFellBehind", "opened 710", "marker"])
        if case let .gap(gap) = events.dropFirst().first {
            #expect(gap.from == told)
            #expect(gap.to > told)
        }
        #expect(driver.seam.snapshot().counts.endsNotReported == 1)
        #expect(driver.seam.snapshot().notObservedSince == nil)
        #expect(driver.violations(1).isEmpty)
    }

    @Test func `a reader that fell behind before observing stopped is told after its resync`() {
        var driver = SeamDriver()
        driver.subscribe(1, limit: 3)
        let root = driver.world.start(700, .agent)
        driver.run()
        for pid: Int32 in 701 ... 705 {
            driver.world.tick()
            driver.world.start(pid, .curl, parent: root)
            driver.run()
        }
        #expect(driver.seam.buffer(of: 1)?.isBehind == true)
        driver.seam.beginOpening(after: .sourceFailed)
        #expect(SeamDriver.shape(driver.read(1)) == [
            "gap subscriberFellBehind", "opened 700", "marker", "not observing",
        ])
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
        #expect(SeamDriver.shape(events).prefix(2) == ["not observing", "gap sourceFailed"])
        if case let .gap(covering) = events.dropFirst().first {
            #expect(covering.from == told)
            #expect(covering.to == driver.world.time)
        }
        #expect(events.contains { $0.session?.root == engineRoot(left) && $0.session?.life.isEnded == true })
        #expect(!driver.seam.isInRun)
        #expect(driver.violations(1).isEmpty)
    }

    @Test func `with no session published yet, observing stopped where the resync it cut off began`() throws {
        // Nothing the readers were told has a moment, and the table is already at the end of the resync's gap.
        var driver = SeamDriver()
        driver.subscribe(1)
        driver.world.start(700, .shell)
        driver.run()
        _ = driver.read(1)
        let told = driver.world.time
        driver.world.tick(3)
        try driver.send(.gap(#require(ObservationGap(
            from: told, to: driver.world.time, reason: .subscriberFellBehind
        ))))
        driver.seam.beginOpening(after: .sourceFailed)
        #expect(driver.read(1) == [.notObserving(since: told)])
        driver.world.tick(10)
        driver.send(.resynchronized)
        driver.world.tick()
        driver.world.start(720, .shell)
        driver.run(settling: false)

        let covering = try #require(ObservationGap(from: told, to: driver.world.time, reason: .sourceFailed))
        #expect(driver.read(1) == [.gap(covering)])
        #expect(driver.violations(1).isEmpty)
    }

    @Test func `after a resync that a second gap voided, observing stopped where the first of the two began`() throws {
        // A later time would claim that the time between the two gaps' starts was observed.
        var driver = SeamDriver()
        driver.subscribe(1)
        let shell = driver.world.start(700, .shell)
        driver.run()
        _ = driver.read(1)
        var from = driver.world.time
        let told = from
        for _ in 0 ..< 2 {
            driver.world.tick(3)
            try driver.send(.gap(#require(ObservationGap(
                from: from, to: driver.world.time, reason: .subscriberFellBehind
            ))))
            try driver.send(.appeared(#require(driver.world.records[shell])))
            from = driver.world.time
        }
        #expect(driver.read(1).isEmpty)

        driver.seam.beginOpening(after: .sourceFailed)

        #expect(driver.read(1) == [.notObserving(since: told)])
        #expect(driver.violations(1).isEmpty)
    }
}
