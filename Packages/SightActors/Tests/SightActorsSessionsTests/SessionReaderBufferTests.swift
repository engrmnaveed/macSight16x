// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// A reader that falls behind (`SessionSource`, "Falling behind"): its buffer holds at most its limit, and when it next
/// asks it is given a gap, a resync and the marker, after which it agrees with a reader that never fell behind.
@Suite("Session reader buffer")
struct SessionReaderBufferTests {
    /// The session that `busy` keeps changing.
    static func start(_ driver: inout SeamDriver) -> ProcessKey {
        let root = driver.world.start(700, .agent)
        driver.run()
        return root
    }

    /// The session of `root` with a member that comes and goes, one change a moment, for `steps` changes; reader 2
    /// takes everything after each.
    static func busy(
        _ driver: inout SeamDriver,
        _ root: ProcessKey,
        steps: Int,
        check: (inout SeamDriver) -> Void = { _ in }
    ) {
        for _ in 0 ..< steps {
            driver.world.tick(0.5)
            if let running = driver.world.records.keys.first(where: { $0.pid == 1000 }),
               driver.world.records[running]?.exit == nil
            {
                driver.world.exit(running)
                driver.world.records[running] = nil
            } else {
                driver.world.start(1000, .curl, parent: root)
            }
            driver.run()
            _ = driver.read(2)
            check(&driver)
        }
    }

    @Test func `a reader that stops reading holds at most its limit, then gets a gap, a resync and the marker`() {
        var driver = SeamDriver()
        driver.subscribe(1)
        driver.subscribe(2)
        var most = 0
        var mostStored = 0
        let root = Self.start(&driver)
        Self.busy(&driver, root, steps: ProviderStream.bufferLimit + 100) { driver in
            most = max(most, driver.seam.buffer(of: 1)?.pendingCount ?? 0)
            mostStored = max(mostStored, driver.seam.buffer(of: 1)?.storedCount ?? 0)
        }
        #expect(most == ProviderStream.bufferLimit)
        #expect(mostStored <= 2 * ProviderStream.bufferLimit)
        #expect(driver.seam.buffer(of: 1)?.isBehind == true)
        #expect(driver.seam.buffer(of: 1)?.pendingCount == 0)

        let caughtUp = driver.read(1)
        #expect(SeamDriver.shape(caughtUp) == ["gap subscriberFellBehind", "opened 700", "marker"])
        #expect(driver.violations(1).isEmpty)
        #expect(driver.violations(2).isEmpty)
        #expect(driver.audits[1]?.goingOn == driver.audits[2]?.goingOn)
        #expect(driver.seam.snapshot().counts.readersFellBehind == 1)
        // The gap starts where what the reader was given ends, and ends at the latest moment published.
        if case let .gap(gap) = caughtUp.first {
            #expect(gap.to == driver.seam.publisher.latest)
            #expect(gap.from < gap.to)
        }
        // From then on it keeps up as the other does.
        Self.busy(&driver, root, steps: 3)
        #expect(SeamDriver.shape(driver.read(1)) == Array(repeating: "changed 700", count: 3))
        #expect(driver.audits[1]?.goingOn == driver.audits[2]?.goingOn)
        #expect(driver.seam.buffer(of: 1)?.storedCount == 0)
    }

    @Test func `a reader that falls behind again before its marker voids the resync, from the end of the gap given`() {
        var driver = SeamDriver()
        driver.subscribe(1, limit: 3)
        driver.subscribe(2)
        let root = Self.start(&driver)
        Self.busy(&driver, root, steps: 5)
        // Only the gap of its resync.
        guard case let .gap(first)? = driver.seam.next(for: 1) else {
            Issue.record("A reader that fell behind is first given a gap.")
            return
        }
        driver.audits[1]?.check(.gap(first))
        Self.busy(&driver, root, steps: 5)
        let rest = driver.read(1)
        #expect(SeamDriver.shape(rest) == ["gap subscriberFellBehind", "opened 700", "marker"])
        if case let .gap(second) = rest.first {
            #expect(second.from == first.to)
        }
        #expect(driver.violations(1).isEmpty)
        #expect(driver.audits[1]?.goingOn == driver.audits[2]?.goingOn)
    }

    @Test func `a reader that falls behind before it was given any moment loses a gap from its start`() throws {
        var driver = SeamDriver()
        driver.subscribe(1, limit: 3)
        driver.subscribe(2)
        let from = driver.world.time
        driver.world.tick(30)
        let gap = try #require(ObservationGap(from: from, to: driver.world.time, reason: .sourceFailed))
        driver.send(.gap(gap))
        let root = Self.start(&driver)
        Self.busy(&driver, root, steps: 5)
        #expect(driver.seam.buffer(of: 1)?.isBehind == true)
        let events = driver.read(1)
        if case let .gap(lost) = events.first {
            #expect(lost.from == gap.from)
        } else {
            Issue.record("A reader that fell behind is first given a gap.")
        }
        #expect(driver.violations(1).isEmpty)
    }

    @Test func `a reader always one event behind stays within its limit and twice its storage`() {
        var driver = SeamDriver()
        driver.subscribe(1, limit: 8)
        driver.subscribe(2)
        let root = Self.start(&driver)
        var most = 0
        Self.busy(&driver, root, steps: 400) { driver in
            // It takes all but the latest event each time.
            while (driver.seam.buffer(of: 1)?.pendingCount ?? 0) > 1 {
                _ = driver.seam.next(for: 1)
            }
            most = max(most, driver.seam.buffer(of: 1)?.storedCount ?? 0)
        }
        #expect(driver.seam.buffer(of: 1)?.timesFellBehind == 0)
        #expect(most <= 2 * 8)
    }

    @Test func `a reader that keeps up holds no storage between steps`() {
        var driver = SeamDriver()
        driver.subscribe(2)
        let root = Self.start(&driver)
        Self.busy(&driver, root, steps: 50)
        #expect(driver.seam.buffer(of: 2)?.storedCount == 0)
        #expect(driver.seam.buffer(of: 2)?.timesFellBehind == 0)
        #expect(driver.violations(2).isEmpty)
    }
}
